# frozen_string_literal: true

module ::Jobs
  # Removes the plugin rows and the API data of a forum user that is gone.
  # Raises while the API is down so Sidekiq retries.
  class SorumatikAccountCleanup < ::Jobs::Base
    def execute(args)
      user_id = args[:user_id].to_i
      return if user_id <= 0

      DiscourseFcmNotifications::AccountDeletion.cleanup_plugin_data!(user_id)
      DiscourseFcmNotifications::AccountDeletion.delete_api_data!(user_id)
    end
  end
end
