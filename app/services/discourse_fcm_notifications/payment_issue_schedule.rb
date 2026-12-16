# frozen_string_literal: true

module DiscourseFcmNotifications
  # When the two "payment failed" pushes go out: the first as soon as daytime
  # allows, the second two days later. Turkey is a fixed UTC+3 (see IstanbulDay).
  module PaymentIssueSchedule
    FIRST_HOUR = 10
    LAST_HOUR = 21 # no push from 21:00
    ROUNDS = 2
    BETWEEN_ROUNDS = 2 * 86_400

    module_function

    # Seconds from [now] to the next moment a push may be sent; 0 in daytime.
    def wait(now = Time.now)
      local = now.getutc + IstanbulDay::OFFSET
      seconds = local.hour * 3600 + local.min * 60 + local.sec
      return 0 if seconds >= FIRST_HOUR * 3600 && seconds < LAST_HOUR * 3600
      seconds < FIRST_HOUR * 3600 ? FIRST_HOUR * 3600 - seconds : (24 + FIRST_HOUR) * 3600 - seconds
    end
  end
end
