# frozen_string_literal: true

module ::Jobs
  # Tells a subscriber that the store could not collect the PRO payment. Asks
  # the API right before each push, so nobody who paid meanwhile gets one.
  class PaymentIssuePush < ::Jobs::Base
    # A weekly plan can fail again in its next period, not sooner.
    ONCE_SECONDS = 5 * 86_400

    # Starts the two pushes; a repeated report of the same problem changes nothing.
    def self.start(user_id, platform)
      key = "sorumatik:payment_issue_push:#{user_id}:#{platform}"
      return false unless Discourse.redis.set(key, '1', nx: true, ex: ONCE_SECONDS)
      plan(DiscourseFcmNotifications::PaymentIssueSchedule.wait, user_id, platform, 1)
      true
    end

    def self.plan(delay, user_id, platform, round)
      Jobs.enqueue_in(delay, :payment_issue_push, user_id: user_id, platform: platform, round: round)
    end

    def execute(args)
      return unless SiteSetting.fcm_notifications_enabled? && SiteSetting.sorumatik_payment_push_enabled

      user = User.find_by(id: args[:user_id])
      return if user.blank? || DiscourseFcmNotifications::Pusher.push_disabled_by_user?(user)

      schedule = DiscourseFcmNotifications::PaymentIssueSchedule
      platform = args[:platform]
      round = args[:round].to_i
      wait = schedule.wait
      # The queue was late and it is night now.
      return self.class.plan(wait, user.id, platform, round) if wait.positive?
      return unless DiscourseFcmNotifications::SorumatikApi.payment_issue(user.id) == platform

      DiscourseFcmNotifications::Pusher.push_payment_issue(user, platform: platform)
      self.class.plan(schedule::BETWEEN_ROUNDS, user.id, platform, round + 1) if round < schedule::ROUNDS
    end
  end
end
