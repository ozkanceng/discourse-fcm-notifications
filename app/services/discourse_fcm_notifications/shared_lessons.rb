# frozen_string_literal: true

require 'json'

module DiscourseFcmNotifications
  # The ready video lessons of the Sorumatik API, read through a 10 minute cache.
  module SharedLessons
    PATH = '/api/v1/sorumatik/lessons'
    KEY = /\A[A-Za-z0-9_-]{1,80}\z/
    CACHE_SECONDS = 600

    module_function

    # { 'title', 'steps' } with the first two steps as plain text, or nil when the
    # lesson does not exist (any more). Raises when the API cannot answer.
    def find(key)
      return nil unless key.to_s.match?(KEY)
      lesson = cached("sorumatik:lesson:#{key}") do
        data = SorumatikApi.request(:get, "#{PATH}/#{key}")
        { 'title' => data['title'].to_s.strip,
          'steps' => SolutionSteps.texts(SolutionSteps.parse(data['raw']), language: data['language'] || 'tr') }
      rescue SorumatikApi::RequestError => e
        raise unless e.code == 404
        {}
      end
      lesson['title'].to_s.empty? ? nil : lesson
    end

    # [{ 'key', 'title', 'subject' }]; empty when the API cannot answer.
    def list
      cached('sorumatik:lessons') do
        Array(SorumatikApi.request(:get, PATH)['lessons']).map { |lesson| lesson.slice('key', 'title', 'subject') }
      end
    rescue StandardError => e
      Rails.logger.warn("sorumatik lessons unavailable: #{e.class}")
      []
    end

    def cached(key)
      stored = Discourse.redis.get(key)
      return JSON.parse(stored) if stored
      yield.tap { |value| Discourse.redis.setex(key, CACHE_SECONDS, JSON.generate(value)) }
    end
  end
end
