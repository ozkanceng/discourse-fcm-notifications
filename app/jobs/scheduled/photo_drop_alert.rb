# frozen_string_literal: true

module ::Jobs
  # Tells the admins when many members uploaded a photo but could not send the
  # question. Totals only.
  class PhotoDropAlert < ::Jobs::Scheduled
    every 1.day

    def execute(_args)
      drops = DiscourseFcmNotifications::PhotoDrops.last_day
      return unless DiscourseFcmNotifications::PhotoDrops.alarm?(drops)

      DiscourseFcmNotifications::AdminAlert.notify(
        :sorumatik_photo_drops,
        drops.merge(percent: (drops[:lost] * 100.0 / drops[:uploaded]).round),
        key: "sorumatik:photo_drop_alert:#{DiscourseFcmNotifications::IstanbulDay.key}",
        seconds: 2 * 86_400,
      )
    end
  end
end
