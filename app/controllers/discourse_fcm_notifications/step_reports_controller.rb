# frozen_string_literal: true

module DiscourseFcmNotifications
  # POST /sorumatik/blackboard-solutions/:topic_id/report
  # The app keeps a report without a 2xx answer and sends it again, so one that
  # can never count (deleted topic, unknown step) is answered with 200 too.
  class StepReportsController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    skip_before_action :preload_json
    before_action :ensure_logged_in

    def create
      RateLimiter.new(current_user, 'sorumatik_step_report_min', 60, 1.minute).performed!
      RateLimiter.new(current_user, 'sorumatik_step_report_day', 200, 1.day).performed!

      topic = Topic.find_by(id: params[:topic_id])
      topic = nil unless topic&.visible? && !topic.private_message? && guardian.can_see?(topic)
      step_index = Integer(params[:step_index].to_s, 10, exception: false)
      solution = topic && step_index && BlackboardSolution.watched(topic_id: topic.id, language: language, fingerprint: fingerprint)
      return render json: { status: 'ignored' } unless solution

      result = StepReport.add!(user_id: current_user.id, solution: solution, step_index: step_index,
                               reason: params[:reason].to_s)
      after_hiding(topic, solution, step_index) if result == :hidden
      render json: { status: result.to_s }
    end

    private

    # The video is hidden already; nothing here may fail the report.
    def after_hiding(topic, solution, step_index)
      Rails.logger.info("blackboard solution_hidden topic=#{topic.id} solution=#{solution.id} step=#{step_index}")
      unless BlackboardSolution.where(topic_id: topic.id, status: 'ready').exists?
        topic.upsert_custom_fields(BLACKBOARD_SOLUTION_FIELD => false)
      end
      reports = StepReport.where(solution_id: solution.id, step_index: step_index).pluck(:reason)
      AdminAlert.notify(
        :sorumatik_step_report,
        { step: step_index + 1, count: reports.size, url: "#{Discourse.base_url}/t/#{topic.id}",
          reasons: reports.map { |reason| StepReport::REASONS.fetch(reason, reason) }.uniq.join(', ') },
        key: "sorumatik:step_report_alert:#{solution.id}", seconds: 30 * 86_400,
      )
    rescue StandardError => e
      Rails.logger.warn("blackboard hidden solution follow-up failed topic=#{topic.id}: #{e.class}")
    end

    def language
      value = params[:language].to_s.downcase
      BlackboardSolution::LANGUAGES.include?(value) ? value : 'tr'
    end

    def fingerprint
      params[:source_fingerprint].to_s[/\A[a-f0-9]{8,128}\z/]
    end
  end
end
