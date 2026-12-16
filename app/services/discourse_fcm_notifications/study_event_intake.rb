# frozen_string_literal: true

require 'json'

module DiscourseFcmNotifications
  # Checks one event the app sends to /sorumatik/study-events/batch and turns it
  # into a table row. Funnel events keep only the fields listed here: never a
  # question, an answer or a name.
  module StudyEventIntake
    # Counted as studying (weekly recap).
    STUDY_TYPES = %w[aiQuizAnswer aiExamQuestion flashcardKnown flashcardReview topicCreated
                     studyTaskCompleted aiSessionStarted].freeze
    USAGE_TYPES = %w[appOpened studyScreenOpened].freeze
    # How a student moves through the app (weekly report).
    FUNNEL = {
      'first_open' => %w[source signed_in],
      'first_value' => %w[source signed_in],
      'guest_question' => %w[step],
      'question_submit_error' => %w[kind step code],
      'lesson_shelf' => %w[action lesson_id],
      'video_step' => %w[step total source],
      'video_finished' => %w[step total source],
      'video_abandoned' => %w[step total source],
      'end_quiz' => %w[action],
      'step_explain' => %w[step reason],
      'step_report' => %w[step reason],
      'reminder_opened' => %w[kind],
      'share_open' => %w[card app_opened],
    }.freeze

    STUDY_FIELDS = %w[id type count metadata focus_area module_type occurred_at].freeze
    KEEP_SECONDS = 180 * 86_400
    MAX_STUDY_BYTES = 8_192
    # A code such as "wifi_lost" or "TYT-12"; free text does not fit.
    CODE = /\A[A-Za-z0-9_.:\-]{1,60}\z/

    module_function

    # { event_id:, event_type:, payload:, occurred_at: }, or nil when it is not stored.
    def normalize(event, now: Time.now)
      return unless event.is_a?(Hash)
      id = event['id'].to_s
      type = event['type'].to_s
      return if id.empty? || id.length > 100
      payload = if FUNNEL.key?(type)
                  funnel_payload(event, FUNNEL[type])
                elsif STUDY_TYPES.include?(type) || USAGE_TYPES.include?(type)
                  study_payload(event)
                end
      return if payload.nil?

      occurred_at = time(event['occurred_at'], now)
      return if occurred_at < now - KEEP_SECONDS
      { event_id: id, event_type: type, payload: payload, occurred_at: occurred_at }
    end

    def funnel_payload(event, fields)
      data = event['metadata'].is_a?(Hash) ? event['metadata'] : {}
      fields.each_with_object({}) do |field, kept|
        value = data[field]
        kept[field] = value if value == true || value == false || value.is_a?(Numeric) ||
                               (value.is_a?(String) && value.match?(CODE))
      end
    end

    def study_payload(event)
      payload = event.slice(*STUDY_FIELDS)
      return payload if JSON.generate(payload).bytesize <= MAX_STUDY_BYTES
      payload = payload.except('metadata')
      payload if JSON.generate(payload).bytesize <= MAX_STUDY_BYTES
    end

    # A missing, broken or future time counts as now. The app writes local time
    # without a zone, so a few hours ahead is normal.
    def time(value, now)
      parsed = Time.zone.parse(value.to_s)
      parsed.nil? || parsed > now + 86_400 ? now : parsed
    rescue ArgumentError, TypeError
      now
    end
  end
end
