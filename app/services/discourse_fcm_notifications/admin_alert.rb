# frozen_string_literal: true

module DiscourseFcmNotifications
  # A private message (and its push) to each human admin, at most one per admin
  # and [key] in [seconds].
  module AdminAlert
    module_function

    def notify(message, params, key:, seconds:)
      User.human_users.where(admin: true, active: true).each do |admin|
        admin_key = "#{key}:#{admin.id}"
        next unless Discourse.redis.set(admin_key, '1', nx: true, ex: seconds)
        begin
          SystemMessage.create_from_system_user(admin, message, params)
        rescue StandardError => e
          Discourse.redis.del(admin_key)
          Rails.logger.error("sorumatik admin alert #{message} failed: #{e.class}: #{e.message}")
        end
      end
    end
  end
end
