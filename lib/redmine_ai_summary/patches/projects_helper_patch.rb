module RedmineAiSummary
  module Patches
    module ProjectsHelperPatch
      # Prepended, not aliased: other plugins patch project_settings_tabs too,
      # and alias_method mixed with prepend on one method recurses.
      def project_settings_tabs
        tabs = super
        project = @project
        return tabs unless project

        enabled = project.module_enabled?(:ai_summary)
        allowed = User.current.allowed_to?(:manage_ai_summary_settings, project)

        if enabled && allowed && tabs.none? { |tab| tab[:name] == 'ai_summary' }
          tabs << {
            name: 'ai_summary',
            partial: 'projects/settings/ai_summary',
            label: :'redmine_ai_summary.settings.project_settings'
          }
        end

        tabs
      end

      # What a refused save entered, or else what is stored
      def ai_summary_project_setting_value(field)
        return @ai_summary_project_setting.read_attribute(field) if @ai_summary_project_setting

        RedmineAiSummary::SettingsResolver.project_setting_value(@project, field)
      end

      # A stored key is not sent to the browser. A new one that was refused is, or the next save would drop it
      def ai_summary_project_api_key_value
        key = ai_summary_project_setting_value(:api_key)
        return key if key.blank? || @ai_summary_project_setting&.api_key_changed?

        RedmineAiSummary::Constants::API_KEY_SENTINEL
      end
    end
  end
end

unless ProjectsHelper.ancestors.include?(RedmineAiSummary::Patches::ProjectsHelperPatch)
  ProjectsHelper.prepend(RedmineAiSummary::Patches::ProjectsHelperPatch)
end
