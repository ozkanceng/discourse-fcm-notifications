# frozen_string_literal: true

module DiscourseFcmNotifications
  # An endpoint only the Sorumatik API calls, with the forum's service token.
  module ApiOnly
    extend ActiveSupport::Concern

    included do
      skip_before_action :preload_json
      skip_before_action :check_xhr
      skip_before_action :verify_authenticity_token
      skip_before_action :redirect_to_login_if_required
      before_action :ensure_service_token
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
