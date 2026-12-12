# frozen_string_literal: true

module DiscourseFcmNotifications
  # The quota day of the app: a calendar day in Europe/Istanbul, a fixed
  # UTC+3 since 2016. The app counts its own limits by the same day
  # (istanbulDateKey), so both renew together at 00:00 in Turkey.
  module IstanbulDay
    OFFSET = 3 * 3600

    module_function

    # Istanbul date of [now], as written in Redis keys.
    def key(now = Time.now)
      (now.getutc + OFFSET).strftime('%Y-%m-%d')
    end

    # Start of the Istanbul day after [now] (21:00 UTC).
    def next_reset(now = Time.now)
      local = now.getutc + OFFSET
      Time.utc(local.year, local.month, local.day) + 86_400 - OFFSET
    end
  end
end
