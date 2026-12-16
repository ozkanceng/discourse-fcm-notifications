# frozen_string_literal: true

module ::Jobs
  # One push to one member of UnicodeApology. Queued only by its rake task.
  class UnicodeApologyPush < ::Jobs::Base
    def execute(args)
      return unless SiteSetting.fcm_notifications_enabled?

      apology = DiscourseFcmNotifications::UnicodeApology
      wait = apology.wait
      # The queue was late and it is evening now: next morning, not all at once.
      return Jobs.enqueue_in(wait + rand(3600), :unicode_apology_push, user_id: args[:user_id]) if wait.positive?

      # Nil for a member who was told, sent a question or turned pushes off meanwhile.
      user = apology.claim(args[:user_id])
      return unless user
      delivered = DiscourseFcmNotifications::Pusher.push_unicode_apology(user, **apology.device(user.id))
      apology.unclaim(user.id) unless delivered
    end
  end
end
