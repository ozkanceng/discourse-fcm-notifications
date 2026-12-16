# frozen_string_literal: true

module DiscourseFcmNotifications
  # The Sorumatik API reports a subscription whose payment failed. Only the API
  # calls this, with the forum's service token.
  class PaymentIssuesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    skip_before_action :preload_json
    skip_before_action :check_xhr
    skip_before_action :verify_authenticity_token
    skip_before_action :redirect_to_login_if_required
    before_action :ensure_service_token

    def create
      user_id = Integer(params[:user_id], exception: false)
      platform = params[:platform].to_s
      unless user_id && Pusher::PAYMENT_ISSUE_LINKS.key?(platform)
        return render json: { error: 'invalid_request' }, status: :unprocessable_entity
      end
      started = Jobs::PaymentIssuePush.start(user_id, platform)
      render json: { status: started ? 'accepted' : 'known' }, status: :accepted
    end

    private

    def ensure_service_token
      token = request.headers['X-Sorumatik-Service-Token'].to_s
      return if SorumatikApi.configured? &&
                SorumatikApi.secure_compare(SiteSetting.sorumatik_api_service_token.to_s.strip, token)
      render json: { error: 'forbidden' }, status: :forbidden
    end
  end
end
