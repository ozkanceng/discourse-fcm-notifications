# frozen_string_literal: true

module DiscourseFcmNotifications
  # The Sorumatik API reports a subscription whose payment failed. Only the API
  # calls this, with the forum's service token.
  class PaymentIssuesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    include ApiOnly

    def create
      user_id = Integer(params[:user_id], exception: false)
      platform = params[:platform].to_s
      unless user_id && Pusher::PAYMENT_ISSUE_LINKS.key?(platform)
        return render json: { error: 'invalid_request' }, status: :unprocessable_entity
      end
      started = Jobs::PaymentIssuePush.start(user_id, platform)
      render json: { status: started ? 'accepted' : 'known' }, status: :accepted
    end
  end
end
