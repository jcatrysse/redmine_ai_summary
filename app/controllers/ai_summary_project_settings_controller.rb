# A refused save shows the project settings again, as ProjectsController#update
# does: with its helpers and its data, those of the tabs of other plugins included.
# Its authorize asks for manage_ai_summary_settings, the permission of this action.
class AiSummaryProjectSettingsController < ProjectsController
  menu_item :settings
  self.accept_api_auth_actions = []

  helper do
    # This page has no address to come back to, so the tabs link to the settings
    def project_settings_tabs
      super.each { |tab| tab[:url] = settings_project_path(@project, tab: tab[:name]) if tab[:partial] }
    end
  end

  def update
    setting = AiSummaryProjectSetting.find_or_initialize_by(project_id: @project.id)
    setting.assign_attributes(project_setting_attributes(setting))

    if setting.save
      flash[:notice] = l(:notice_successful_update)
      redirect_to settings_project_path(@project, tab: 'ai_summary')
    else
      @ai_summary_project_setting = setting
      params[:tab] = 'ai_summary'
      settings
      no_store
      render action: 'settings'
    end
  end

  private

  def find_project
    @project = Project.find(params[:project_id])
  end

  def project_setting_attributes(setting)
    raw = params.fetch(:ai_summary_settings, {})
    attributes = {
      auto_generate: boolean_param(raw[:auto_generate]),
      auto_requires_existing_summary: boolean_param(raw[:auto_requires_existing_summary]),
      subtask_summary_max_depth: number_param(raw[:subtask_summary_max_depth]),
      api_endpoint: raw[:api_endpoint].presence,
      api_key: normalize_api_key(raw[:api_key], setting),
      model: raw[:model].presence,
      model_parameters_json: normalize_json_param(raw[:model_parameters_json]),
      system_prompt: raw[:system_prompt].presence,
      debug_logging: boolean_param(raw[:debug_logging]),
      include_journal_changes: boolean_param(raw[:include_journal_changes])
    }
    # The tab does not show this one: a value saved before stays
    attributes[:max_completion_tokens] = number_param(raw[:max_completion_tokens]) if raw.key?(:max_completion_tokens)
    attributes
  end

  def normalize_json_param(value)
    return nil if value.nil? || value.to_s.strip.empty?

    value.to_s
  end

  def number_param(value)
    return nil if value.nil? || value.to_s.strip.empty?

    value.to_i
  end

  def boolean_param(value)
    return nil if value.nil? || value.to_s.strip.empty?

    ActiveModel::Type::Boolean.new.cast(value)
  end

  def normalize_api_key(submitted, setting)
    return nil if submitted.nil? || submitted.to_s.strip.empty?

    sentinel = RedmineAiSummary::Constants::API_KEY_SENTINEL
    return setting.api_key if submitted == sentinel

    submitted
  end
end
