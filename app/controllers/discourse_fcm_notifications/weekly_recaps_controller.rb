# frozen_string_literal: true

module DiscourseFcmNotifications
  # GET /sorumatik/weekly-recap: the numbers behind the weekly push.
  class WeeklyRecapsController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    skip_before_action :preload_json
    before_action :ensure_logged_in

    def show
      RateLimiter.new(current_user, 'sorumatik_weekly_recap', 20, 1.minute).performed!
      render json: WeeklyRecap.for_user(current_user)
    end
  end
end
