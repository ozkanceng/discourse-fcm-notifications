# frozen_string_literal: true

module ::Jobs
  class WeeklySmartRecap < ::Jobs::Scheduled
    # Hourly, so nobody's local Sunday 19:00 is missed. Sends nothing until an
    # admin switches sorumatik_weekly_recap_push_enabled on.
    every 1.hour

    WINDOW = 7.days

    def execute(args)
      return unless SiteSetting.sorumatik_weekly_recap_push_enabled

      users = if args[:user_id].present?
                [User.find_by(id: args[:user_id])].compact
              else
                user_ids = DiscourseFcmNotifications::SorumatikStudyEvent
                  .where(event_type: DiscourseFcmNotifications::WeeklyRecap::TYPES)
                  .where("occurred_at >= ?", WINDOW.ago)
                  .distinct
                  .pluck(:user_id)
                User.where(id: user_ids).to_a
              end

      users.each { |user| send_recap_if_due(user) }
    end

    private

    def send_recap_if_due(user)
      return unless user

      user_tz = (user.user_option&.timezone if user.respond_to?(:user_option)).presence ||
                (SiteSetting.default_timezone if defined?(SiteSetting))
      zone = ActiveSupport::TimeZone[user_tz.to_s] || Time.zone
      now = zone.now
      return unless now.sunday? && now.hour == 19

      key = "sorumatik:smart_recap:#{user.id}:#{now.to_date}"
      return if Discourse.redis.get(key) || DiscourseFcmNotifications::Pusher.push_disabled_by_user?(user)

      recap = DiscourseFcmNotifications::WeeklyRecap.for_user(user)
      return if recap[:activities] < DiscourseFcmNotifications::WeeklyRecap::MIN_ACTIVITIES

      if DiscourseFcmNotifications::Pusher.push_weekly_recap(user, recap)
        Discourse.redis.setex(key, 8.days.to_i, 'sent')
      end
    rescue StandardError => e
      Rails.logger.error("Sorumatik weekly recap failed for user #{user&.id}: #{e.class}: #{e.message}")
    end
  end
end
