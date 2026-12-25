# frozen_string_literal: true

module RedmineAiSummary
  # Whom a summary is written for: the user who asks for it and everybody who can
  # open the issue, because there is one summary per issue and they all read it.
  # Only what all of them may see goes to the provider.
  class Audience
    # redmine_view_issue_description refuses the issue page (not Issue#visible?)
    # to users without view_issue_description.
    def self.opens?(issue, user)
      return false unless issue.visible?(user)
      return true unless issue.respond_to?(:description_access_granted?)

      user.admin? ||
        (issue.assigned_to.present? && user.is_or_belongs_to?(issue.assigned_to)) ||
        (issue.respond_to?(:watcher_access_granted?) && issue.watcher_access_granted?(user)) ||
        issue.description_access_granted?(user)
    end

    def initialize(issue, requester)
      @project = issue.project
      @users = [requester] + others(issue).select { |user| self.class.opens?(issue, user) }
      @view_changesets = {}
      @hidden_fields = {}
    end

    def sees?(issue)
      @users.all? { |user| issue.visible?(user) }
    end

    def opens?(issue)
      @users.all? { |user| self.class.opens?(issue, user) }
    end

    # Custom fields per role, related issues, and what plugins hide in the history.
    def visible_details(journal)
      @representatives ||= @users.uniq { |user| [user.admin?, user.roles_for_project(@project).map(&:id).sort] }
      @representatives.inject(journal.details.to_a) { |details, user| details & journal.visible_details(user) }
                      .select { |detail| detail.property != 'relation' || related_issue_seen?(detail) }
    end

    def sees_changeset?(changeset)
      project = changeset.repository.project
      @view_changesets.fetch(project.id) do |id|
        @view_changesets[id] = @users.all? { |user| user.allowed_to?(:view_changesets, project) }
      end
    end

    # Core fields that redmine_issue_field_visibility hides for some of them.
    def hides?(field, project)
      return false unless defined?(::RedmineIssueFieldVisibility)

      @hidden_fields[project.id] ||= @users.flat_map { |user| ::RedmineIssueFieldVisibility.hidden_core_fields(user, project) }
      @hidden_fields[project.id].include?(field)
    end

    private

    # A public project is open to everybody who is not a member too, and a private
    # issue in it to its author and assignee.
    def others(issue)
      return @project.users.to_a unless @project.is_public?

      assignees = issue.assigned_to.is_a?(Group) ? issue.assigned_to.users.to_a : [issue.assigned_to]
      anonymous = User.anonymous unless Setting.login_required?
      (@project.users.to_a + [issue.author, *assignees, User.new, anonymous]).compact
    end

    def related_issue_seen?(detail)
      issue = Issue.find_by(id: detail.value || detail.old_value)
      issue.present? && sees?(issue)
    end
  end
end
