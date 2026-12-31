# frozen_string_literal: true

require_relative '../test_helper'

# Who opens and saves the AI Summary tab of the project settings: the holder of
# manage_ai_summary_settings, while the module is on and the project is open.
class AiSummaryProjectSettingsAccessTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :versions, :issue_categories

  def setup
    @project = Project.find(1)
    @project.enable_module!(:ai_summary)
  end

  # jsmith, with one role that holds these permissions and nothing else.
  def log_in_with(*permissions)
    role = Role.create!(name: 'Settings visitor', permissions: permissions)
    Member.find_by!(project_id: 1, user_id: 2).update!(role_ids: [role.id])
    log_user('jsmith', 'jsmith')
  end

  def save_model(name)
    put '/projects/ecookbook/ai_summary_settings', params: { ai_summary_settings: { model: name } }
  end

  def saved_model
    AiSummaryProjectSetting.where(project_id: 1).pick(:model)
  end

  def assert_no_settings
    get '/projects/ecookbook'
    assert_response :success
    assert_select '#main-menu a.settings', count: 0
    get '/projects/ecookbook/settings'
    assert_response :forbidden
  end

  # An older value: the tab does not show it, a summary still uses it
  def test_a_save_of_the_tab_keeps_the_token_limit
    AiSummaryProjectSetting.create!(project_id: 1, max_completion_tokens: 750, model: 'model-a')
    log_in_with(:manage_ai_summary_settings)

    get '/projects/ecookbook/settings/ai_summary'
    names = css_select('#tab-content-ai_summary [name^="ai_summary_settings"]').pluck('name')
    assert_not_empty names
    put '/projects/ecookbook/ai_summary_settings', params: names.index_with('').merge('ai_summary_settings[model]' => 'model-b')

    assert_redirected_to '/projects/ecookbook/settings/ai_summary'
    assert_equal ['model-b', 750], AiSummaryProjectSetting.where(project_id: 1).pick(:model, :max_completion_tokens)

    # One that is sent is saved, as before
    { '900' => 900, '' => nil }.each do |sent, saved|
      put '/projects/ecookbook/ai_summary_settings', params: { ai_summary_settings: { max_completion_tokens: sent } }
      assert_equal [saved], AiSummaryProjectSetting.where(project_id: 1).pluck(:max_completion_tokens)
    end
  end

  def test_the_permission_alone_opens_the_tab_and_saves_it
    log_in_with(:manage_ai_summary_settings)

    get '/projects/ecookbook'
    assert_select '#main-menu a.settings', count: 1
    get '/projects/ecookbook/settings'
    assert_response :success
    tabs = css_select('#content div.tabs a[id^="tab-"]').pluck('id')
    assert_includes tabs, 'tab-ai_summary'
    assert_empty tabs & %w[tab-info tab-members tab-versions]

    save_model('model-a')
    assert_redirected_to '/projects/ecookbook/settings/ai_summary'
    follow_redirect!
    assert_response :success
    assert_select '#flash_notice', text: 'Successful update.'
    assert_equal 'model-a', saved_model
  end

  def test_a_refused_save_shows_the_permission_alone_the_same_tabs
    log_in_with(:manage_ai_summary_settings)
    get '/projects/ecookbook/settings'
    tabs = css_select('#content div.tabs a[id^="tab-"]').pluck('id')

    put '/projects/ecookbook/ai_summary_settings', params: { ai_summary_settings: { model_parameters_json: '[1, 2' } }

    assert_response :success
    assert_select '#tab-content-ai_summary #errorExplanation'
    assert_equal tabs, css_select('#content div.tabs a[id^="tab-"]').pluck('id')
    %w[info members issues versions categories repositories boards activities].each do |tab|
      assert_select "#tab-#{tab}, #tab-content-#{tab}", count: 0
    end
  end

  def test_a_member_without_the_permission_saves_nothing
    log_in_with(:edit_project, :select_project_modules, :manage_members)

    ['{}', '[1, 2'].each do |json|
      put '/projects/ecookbook/ai_summary_settings', params: { ai_summary_settings: { model: 'model-a',
                                                                                      model_parameters_json: json } }
      assert_response :forbidden
    end
    assert_nil saved_model
  end

  def test_the_permission_opens_no_settings_with_the_module_off_or_in_a_closed_project
    log_in_with(:manage_ai_summary_settings)

    @project.disable_module!(:ai_summary)
    assert_no_settings

    @project.enable_module!(:ai_summary)
    @project.close
    assert_no_settings
  end

  def test_another_permission_does_not_open_the_settings
    log_in_with(:view_issues)

    assert_no_settings
  end

  def test_an_administrator_saves_only_where_the_tab_is_shown
    log_user('admin', 'admin')

    save_model('model-a')
    assert_equal 'model-a', saved_model

    @project.close
    save_model('model-b')
    assert_response :forbidden

    @project.reopen
    @project.disable_module!(:ai_summary)
    save_model('model-b')
    assert_response :forbidden
    assert_equal 'model-a', saved_model
  end

  def test_the_condition_of_the_caller_reaches_the_check_of_the_tab
    log_in_with(:manage_ai_summary_settings)
    settings = { controller: 'projects', action: 'settings' }

    assert User.find(2).allowed_to?(settings, @project) { true }
    refute User.find(2).allowed_to?(settings, @project) { false }
  end
end
