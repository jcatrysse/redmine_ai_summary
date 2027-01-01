require_relative '../test_helper'

class IssuePageAiSummaryTest < ActionController::TestCase
  tests IssuesController

  fixtures :projects, :users, :roles, :members, :member_roles, :enabled_modules,
           :issues, :issue_statuses, :trackers, :projects_trackers, :enumerations,
           :journals, :journal_details, :workflows

  def setup
    @request.session[:user_id] = 1
    EnabledModule.find_or_create_by!(project_id: 1, name: 'ai_summary')
    IssueSummary.create!(issue_id: 1, summary: 'Summary text', status: 'stale', error_message: 'API "error"')
  end

  def test_summary_actions_carry_svg_icons
    get :show, params: { id: 1 }

    assert_response :success
    # Redmine 6+: the icon-* CSS backgrounds are gone, icons are SVG sprites.
    assert_select '#generate-summary-button svg use[href$=?]', '#icon--summary'
    assert_select '#regenerate-summary-button svg use[href$=?]', '#icon--summary'
    assert_select '#issue-summary [data-action=copy_error] svg use[href$=?]', '#icon--warning'
    assert_select '#issue-summary [data-action=copy_error]', text: 'Last error: API "error"'
    assert_select '#issue-summary a[data-action=quote] svg use[href$=?]', '#icon--comment'
    assert_select '#issue-summary a[data-action=copy] svg use[href$=?]', '#icon--copy'
    assert_select '#issue-summary a.icon-del svg use[href$=?]', '#icon--del'
  end

  def test_the_time_of_the_summary_as_the_user_sets_it
    IssueSummary.update_all(updated_by: 2, updated_at: Time.utc(2026, 3, 4, 22, 30))
    User.find(1).pref.update!(time_zone: 'Brussels')

    with_settings date_format: '%d/%m/%Y', time_format: '%H:%M' do
      get :show, params: { id: 1 }
    end
    assert_select '#issue-summary small', text: 'updated by John Smith on 04/03/2026 23:30'
  end

  def test_a_closed_project_shows_the_summary_without_a_way_to_change_it
    Project.find(1).close
    get :show, params: { id: 1 }

    assert_response :success
    assert_select '#issue-summary', text: /Summary text/
    assert_select '#generate-summary-button, #regenerate-summary-button', count: 0
    assert_select '#issue-summary a.icon-del, #issue-summary a[data-action=quote]', count: 0
  end

  def test_the_block_is_hidden_until_there_is_something_to_show
    { { summary: 'Summary text', status: 'up_to_date', error_message: nil } => false,
      { summary: nil, status: 'stale', error_message: 'API error' } => false,
      { summary: nil, status: 'generating', error_message: nil } => false,
      { summary: nil, status: 'stale', error_message: nil } => true }.each do |attributes, hidden|
      IssueSummary.update_all(attributes)
      get :show, params: { id: 1 }
      assert_select '#issue-summary[hidden]', { count: hidden ? 1 : 0 }, attributes.inspect
    end

    IssueSummary.delete_all
    get :show, params: { id: 1 }
    # The "..." menu takes the button from the hidden block
    assert_select '#issue-summary[hidden] #generate-summary-button'
  end

  def test_nothing_on_the_issue_page_with_the_module_off
    Project.find(1).disable_module!(:ai_summary)
    get :show, params: { id: 1 }

    assert_response :success
    assert_select '#issue-summary', count: 0
  end
end
