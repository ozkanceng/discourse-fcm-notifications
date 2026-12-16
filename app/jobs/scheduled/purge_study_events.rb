# frozen_string_literal: true

module ::Jobs
  # Study and funnel events are kept for 180 days.
  class PurgeStudyEvents < ::Jobs::Scheduled
    every 1.day

    BATCH = 5_000

    def execute(_args)
      old = DiscourseFcmNotifications::SorumatikStudyEvent.where(
        'occurred_at < ?', Time.zone.now - DiscourseFcmNotifications::StudyEventIntake::KEEP_SECONDS,
      )
      loop { break if old.limit(BATCH).delete_all < BATCH }
    end
  end
end
