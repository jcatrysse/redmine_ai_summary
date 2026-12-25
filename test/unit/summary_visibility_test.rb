# frozen_string_literal: true

require_relative '../test_helper'

# There is one summary per issue and everybody who opens the issue reads it, so the
# provider gets only what all of them, and the user who asks for it, may see.
class SummaryVisibilityTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :issues, :issue_statuses, :trackers, :projects_trackers, :enumerations, :workflows,
           :repositories, :changesets

  setup do
    @admin = User.find(1)
    @manager = User.find(2)   # role 1 in project 1
    @developer = User.find(3) # role 2 in project 1
    @project = Project.find(1)
    @project.update_column(:is_public, false)
    [1, 2].each do |id|
      role = Role.find(id)
      role.update!(issues_visibility: 'all')
      role.add_permission!(:view_issues, :view_changesets)
      role.add_permission!(:view_issue_description) if Redmine::AccessControl.permission(:view_issue_description)
    end
    @issue = issue('Pump', description: 'Main text')
    RedmineAiSummary::SettingsResolver.stubs(:include_journal_changes?).returns(true)
  end

  def issue(subject, attributes = {})
    Issue.generate!({ project_id: 1, author: @admin, subject: subject, assigned_to: nil }.merge(attributes))
  end

  def field(name, *roles)
    IssueCustomField.create!(name: name, field_format: 'string', is_for_all: true, trackers: Tracker.all,
                             visible: roles.empty?, roles: roles)
  end

  def change(notes, *details)
    journal = Journal.create!(journalized: @issue, user: @admin, notes: notes)
    details.each { |property, key, value| journal.details.create!(property: property, prop_key: key.to_s, value: value) }
    journal
  end

  def sent(user = @admin, depth = 0)
    RedmineAiSummary::SummaryGenerator.send(:issue_data_for, Issue.find(@issue.id), user, subtask_max_depth: depth)
  end

  def changed(data)
    data[:notes].flat_map { |note| note[:details].map { |detail| detail[:value] } }
  end

  def test_a_field_of_one_role_is_not_sent_whoever_asks
    change('', ['cf', field('Open').id, 'open value'], ['cf', field('Price', Role.find(1)).id, 'limited value'])

    [@admin, @manager, @developer].each { |user| assert_equal ['open value'], changed(sent(user)), user.login }
  end

  def test_a_field_that_every_reader_sees_is_sent
    change('', ['cf', field('Price', Role.find(1), Role.find(2)).id, 'shared value'])

    assert_equal ['shared value'], changed(sent)
  end

  def test_nobody_is_sent_more_than_the_user_who_asks_may_see
    change('', ['cf', field('Price', Role.find(1), Role.find(2)).id, 'shared value'])
    outsider = User.find(4)
    refute @issue.visible?(outsider)

    assert_empty changed(sent(outsider))
  end

  def test_a_public_project_is_read_by_everybody
    @project.update_column(:is_public, true)
    [Role.non_member, Role.anonymous].each { |role| role.add_permission!(:view_issue_description) } if Redmine::AccessControl.permission(:view_issue_description)
    change('', ['cf', field('Price', Role.find(1), Role.find(2)).id, 'shared value'])

    assert_empty changed(sent)
  end

  def test_the_author_and_the_assignee_of_a_private_issue_in_a_public_project_read_it
    @project.update_column(:is_public, true)
    Role.non_member.update!(issues_visibility: 'default')
    Role.non_member.add_permission!(:view_issue_description) if Redmine::AccessControl.permission(:view_issue_description)
    change('', ['cf', field('Price', Role.find(1), Role.find(2)).id, 'shared value'])
    @issue.update_columns(is_private: true)
    assert_equal ['shared value'], changed(sent)

    outsider = User.find(4)
    group = Group.generate!
    group.users << outsider
    [{ author_id: outsider.id }, { assigned_to_id: outsider.id }, { assigned_to_id: group.id }].each do |attributes|
      @issue.update_columns({ author_id: @admin.id, assigned_to_id: nil }.merge(attributes))
      # redmine_view_issue_description may refuse the page to the author
      reads = RedmineAiSummary::Audience.opens?(Issue.find(@issue.id), outsider)
      assert reads || attributes.key?(:author_id), attributes.inspect
      assert_equal (reads ? [] : ['shared value']), changed(sent), attributes.inspect
    end
  end

  def test_a_change_of_which_nothing_may_be_seen_leaves_no_trace
    hidden = field('Price', Role.find(1))
    change('', ['cf', hidden.id, 'limited value'])
    noted = change('With a note', ['cf', hidden.id, 'limited value'])
    noted.update_column(:created_on, 1.minute.from_now)

    data = sent
    assert_equal ['With a note'], data[:notes].pluck(:notes)
    refute_includes data.to_json, 'limited value'
    refute_includes data.to_json, 'Price'
  end

  def test_a_deleted_field_is_not_sent
    change('Note', ['cf', 999_999, 'left behind'])

    assert_empty changed(sent)
  end

  def test_a_relation_with_an_issue_not_everybody_sees_is_not_sent
    seen = issue('Seen')
    hidden = issue('Hidden', is_private: true)
    Role.find(2).update!(issues_visibility: 'default')
    change('', ['relation', 'relates', seen.id.to_s], ['relation', 'relates', hidden.id.to_s])

    assert_equal [seen.id.to_s], changed(sent)
  end

  def test_commit_messages_only_when_everybody_sees_the_repository
    @issue.changesets << Changeset.find(100)
    assert_equal 1, sent[:changes].size

    Role.find(2).remove_permission!(:view_changesets)
    assert_empty sent[:changes]
  end

  def test_subtasks_only_when_everybody_sees_them
    issue('Here', parent_issue_id: @issue.id)
    elsewhere = issue('Elsewhere', parent_issue_id: @issue.id)
    elsewhere.update_column(:project_id, 5) # the developer is no member there
    Project.find(5).update_column(:is_public, false)
    refute Issue.find(elsewhere.id).visible?(@developer)

    assert_equal ['Here'], sent(@admin, 1)[:subtasks].pluck(:subject)
  end

  def test_who_cannot_open_the_issue_does_not_count
    Role.find(2).remove_permission!(:view_issues)
    change('', ['cf', field('Price', Role.find(1)).id, 'limited value'])

    assert_equal ['limited value'], changed(sent(@manager))
    assert_empty changed(sent(@developer))
  end

  # ------------------------------------------------------------ redmine_issue_field_visibility

  if defined?(RedmineIssueFieldVisibility)
    def hide(role, *fields)
      Setting.plugin_redmine_issue_field_visibility = { 'hiddenfields' => { role.id.to_s => fields.index_with { '1' } } }
    end

    def test_core_fields_hidden_for_a_role_are_not_sent
      issue('Child', parent_issue_id: @issue.id, description: 'Child text', assigned_to: @manager)
      change('', ['attr', 'priority_id', IssuePriority.first.id.to_s], ['attr', 'done_ratio', '50'])
      data = sent(@admin, 1)
      assert_equal ['Main text', 'Child text', @manager.name],
                   [data[:description], data[:subtasks][0][:description], data[:subtasks][0][:assigned_to]]
      assert_equal [IssuePriority.first.name, '50'], changed(data)

      hide(Role.find(2), 'description', 'assigned_to_id', 'priority_id')
      [@admin, @manager, @developer].each do |user|
        data = sent(user, 1)
        assert_equal [nil, nil, nil], [data[:description], data[:subtasks][0][:description], data[:subtasks][0][:assigned_to]]
        assert_equal ['50'], changed(data)
      end
    end
  else
    def test_works_without_redmine_issue_field_visibility
      issue('Child', parent_issue_id: @issue.id, description: 'Child text', assigned_to: @manager)
      data = sent(@admin, 1)
      assert_equal ['Main text', 'Child text', @manager.name],
                   [data[:description], data[:subtasks][0][:description], data[:subtasks][0][:assigned_to]]
    end
  end

  # ------------------------------------------------------------ redmine_view_issue_description

  if Redmine::AccessControl.permission(:view_issue_description)
    def test_description_of_a_subtask_not_everybody_opens_is_not_sent
      @issue.update!(assigned_to: @developer)
      issue('Child', parent_issue_id: @issue.id, description: 'Child text')
      assert_equal 'Child text', sent(@admin, 1)[:subtasks][0][:description]

      Role.find(2).remove_permission!(:view_issue_description)
      assert_equal ['Child', nil], sent(@admin, 1)[:subtasks][0].values_at(:subject, :description)
    end
  end
end
