module RedmineAiSummary
  module Hooks
    class IssueShowHook < Redmine::Hook::ViewListener
      def view_issues_show_description_bottom(context = {})
        return unless User.current.allowed_to?(:view_issue_summary, context[:project])
        context[:controller].send(:render_to_string, {
          partial: 'ai_summaries/summary',
          locals: context
        })
      end
    end
  end
end
