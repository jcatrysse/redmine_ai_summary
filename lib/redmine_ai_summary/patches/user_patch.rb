# frozen_string_literal: true

module RedmineAiSummary
  module Patches
    # Opens Project settings for a user who sees the AI Summary tab there. The
    # permission does not map projects#settings: with the module off, a role
    # that holds it would then get a Settings page without any tab.
    module UserPatch
      def allowed_to?(action, context, options = {}, &)
        super || (context.is_a?(Project) && action.is_a?(Hash) &&
                  action[:controller] == 'projects' && action[:action] == 'settings' &&
                  allowed_to?(:manage_ai_summary_settings, context, options, &))
      end
    end
  end
end

User.prepend RedmineAiSummary::Patches::UserPatch
