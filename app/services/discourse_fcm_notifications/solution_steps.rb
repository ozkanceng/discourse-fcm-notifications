# frozen_string_literal: true

require 'json'

module DiscourseFcmNotifications
  # Reads the steps of a Kara Tahta solution: one an app stored, or the model's
  # answer of a finished job or a shared lesson.
  module SolutionSteps
    MAX_TEXT = 400

    module_function

    def of(solution)
      solution = parse(solution['raw']) if solution.is_a?(Hash) && solution['raw'].is_a?(String)
      steps = solution.is_a?(Hash) ? solution['steps'] : nil
      steps.is_a?(Array) ? steps.select { |step| step.is_a?(Hash) } : []
    end

    # The model sometimes writes a code fence around its JSON.
    def parse(raw)
      JSON.parse(raw.to_s[/\{.*\}/m].to_s)
    rescue JSON::ParserError, ArgumentError
      nil
    end

    # What the teacher says in the first steps, as plain text.
    def texts(solution, language: 'tr', count: 2)
      of(solution).first(count).map { |step| plain(spoken(step), language) }.reject(&:empty?)
    end

    def spoken(step)
      return step['speech_text'] if step['speech_text'].is_a?(String) && !step['speech_text'].strip.empty?
      return step['speech'] if step['speech'].is_a?(String)
      segments = step['segments'].is_a?(Array) ? step['segments'] : []
      segments.map { |segment| segment.is_a?(Hash) ? segment['text'].to_s : '' }.join(' ')
    end

    # Formulas become words, the rest of their markup goes. The page escapes it.
    def plain(text, language = 'tr')
      words = BlackboardTtsService.clean_speech_math(text.to_s.scrub('')[0, 4096], language: language)
      words = words.gsub(/[$*`\u0000-\u001f]/, ' ').squeeze(' ').gsub(/ ([.,])/, '\1').strip
      words.length > MAX_TEXT ? "#{words[0, MAX_TEXT].rstrip}…" : words
    end
  end
end
