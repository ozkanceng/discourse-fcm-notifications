# frozen_string_literal: true

module DiscourseFcmNotifications
  # The Sorumatik API reports that the monthly AI budget is almost or fully used.
  # Each admin gets one private message (and its push) per month and level.
  class AiBudgetAlertsController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    include ApiOnly

    MESSAGES = { 80 => :sorumatik_ai_budget_almost, 100 => :sorumatik_ai_budget_used }.freeze
    ONCE_SECONDS = 40 * 86_400

    def create
      month = params[:month].to_s
      message = MESSAGES[params[:level].to_i]
      unless message && month.match?(/\A\d{4}-\d{2}\z/)
        return render json: { error: 'invalid_request' }, status: :unprocessable_entity
      end

      key = "sorumatik:ai_budget_alert:#{month}:#{params[:level].to_i}"
      first = Discourse.redis.set(key, '1', nx: true, ex: ONCE_SECONDS)
      if first
        begin
          amounts = { spent: params[:spent].to_f.round, limit: params[:limit].to_f.round }
          User.human_users.where(admin: true, active: true).each do |admin|
            SystemMessage.create_from_system_user(admin, message, amounts)
          end
        rescue StandardError
          Discourse.redis.del(key) # the API sends it again
          raise
        end
      end
      render json: { status: first ? 'accepted' : 'known' }, status: :accepted
    end
  end
end
