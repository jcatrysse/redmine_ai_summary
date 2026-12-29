# frozen_string_literal: true

require_relative '../test_helper'

# A save with a wrong value shows the tab again, with the error and what was typed.
class AiSummaryProjectSettingsRefusedTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :versions, :issue_categories

  def setup
    Project.find(1).enable_module!(:ai_summary)
    Role.find(1).add_permission!(:manage_ai_summary_settings)
  end

  def save(values)
    put '/projects/ecookbook/ai_summary_settings', params: { ai_summary_settings: values }
  end

  def test_a_refused_save_shows_the_tab_with_the_error_and_the_typed_values
    log_user('jsmith', 'jsmith')
    save(model: 'model-a', model_parameters_json: '[1, 2', auto_generate: '1', subtask_summary_max_depth: '-1')

    assert_response :success
    assert_nil AiSummaryProjectSetting.find_by(project_id: 1)
    assert_select '#main-menu a.settings.selected'
    assert_select '#tab-ai_summary.selected'
    assert_select '#tab-content-ai_summary' do
      assert_select '#errorExplanation li', text: 'Model parameters (JSON) is invalid'
      assert_select '#errorExplanation li', text: 'Max subtask depth must be greater than or equal to 0'
      assert_select 'input[name=?][value=?]', 'ai_summary_settings[model]', 'model-a'
      assert_select 'input[name=?][value=?]', 'ai_summary_settings[subtask_summary_max_depth]', '-1'
      assert_select 'textarea[name=?]', 'ai_summary_settings[model_parameters_json]', text: '[1, 2'
      assert_select 'select[name=?] option[selected][value="1"]', 'ai_summary_settings[auto_generate]'
    end
  end

  def test_the_tabs_of_a_refused_save_link_to_the_project_settings
    log_user('jsmith', 'jsmith')
    save(model_parameters_json: '[1, 2')

    links = css_select('#content div.tabs a[id^="tab-"]')
    assert_operator links.size, :>, 2
    links.each { |link| assert_equal "/projects/ecookbook/settings/#{link['id'].delete_prefix('tab-')}", link['href'] }
  end

  def test_a_refused_save_keeps_a_new_api_key_and_does_not_show_the_stored_one
    AiSummaryProjectSetting.create!(project_id: 1, api_key: 'stored-key')
    log_user('jsmith', 'jsmith')

    save(api_key: RedmineAiSummary::Constants::API_KEY_SENTINEL, model_parameters_json: '[1, 2')
    assert_select 'input[name=?][value=?]', 'ai_summary_settings[api_key]', RedmineAiSummary::Constants::API_KEY_SENTINEL
    assert_not_includes response.body, 'stored-key'

    save(api_key: 'new-key', model_parameters_json: '[1, 2')
    assert_select 'input[name=?][value=?]', 'ai_summary_settings[api_key]', 'new-key'
    assert_equal 'no-store', response.headers['Cache-Control']
  end

  # ProjectsController, whose page this shows, takes API keys for its own update
  def test_the_rest_api_does_not_save_the_settings
    with_settings rest_api_enabled: '1' do
      put '/projects/ecookbook/ai_summary_settings.json', params: { ai_summary_settings: { model: 'model-a' } },
                                                          headers: credentials('jsmith')
    end
    assert_response :forbidden
    assert_nil AiSummaryProjectSetting.find_by(project_id: 1)
  end
end
