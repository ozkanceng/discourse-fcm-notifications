# frozen_string_literal: true
# Standalone unit tests: ruby test/step_report_test.rb
require 'minitest/autorun'

class Object
  def blank?; respond_to?(:empty?) ? empty? : !self; end
  def present?; !blank?; end
end
class String
  def blank?; strip.empty?; end
end
# As much of ActiveRecord as the two models need.
module ActiveRecord
  class Base
    class << self
      attr_accessor :table_name
      def rows; @rows ||= []; end
      def belongs_to(*); end
      def validates(*); end
      def validate(*); end
      def where(conditions); Rows.new(rows.select { |row| conditions.all? { |key, value| Array(value).include?(row[key]) } }); end
      def find_or_initialize_by(keys); where(keys).first || new(keys); end
    end
    def initialize(values = {}); @values = values; end
    def [](key); @values[key]; end
    def update!(values); @values.merge!(values); self.class.rows << self unless self.class.rows.include?(self); end
    alias update_columns update!
    def with_lock; yield; end
    def method_missing(name, *args); @values.key?(name) ? @values[name] : super; end
    def respond_to_missing?(name, all = false); @values.key?(name) || super; end
  end
  class Rows < Array
    def where(conditions); Rows.new(select { |row| conditions.all? { |key, value| Array(value).include?(row[key]) } }); end
    def order(keys); Rows.new(sort_by { |row| keys.map { |key, _| -row[key].to_i } }); end
  end
end
class Time
  def self.zone; self; end
end
require_relative '../app/services/discourse_fcm_notifications/blackboard_tts_service'
require_relative '../app/services/discourse_fcm_notifications/solution_steps'
require_relative '../app/models/discourse_fcm_notifications/blackboard_solution'
require_relative '../app/models/discourse_fcm_notifications/step_report'

class StepReportTest < Minitest::Test
  Solution = DiscourseFcmNotifications::BlackboardSolution
  Report = DiscourseFcmNotifications::StepReport
  Steps = DiscourseFcmNotifications::SolutionSteps
  KEY = 'a' * 64

  def setup
    Solution.rows.clear
    Report.rows.clear
  end

  def video(id, status: 'ready', schema: 5, fingerprint: KEY, json: { 'steps' => [{ 'speech_text' => 'Bir' }, { 'speech_text' => 'İki' }] })
    Solution.new(id: id, topic_id: 9, language: 'tr', status: status, schema_version: schema, created_at: id,
                 source_fingerprint: fingerprint, solution_json: json).tap { |solution| Solution.rows << solution }
  end

  def report(user, solution, step: 1, reason: 'wrong_math')
    Report.add!(user_id: user, solution: solution, step_index: step, reason: reason)
  end

  def watched(fingerprint = KEY)
    Solution.watched(topic_id: 9, language: 'tr', fingerprint: fingerprint)
  end

  def test_two_students_on_the_same_step_hide_the_video
    solution = video(1)
    assert_equal :reported, report(1, solution)
    assert_equal :reported, report(1, solution, reason: 'other'), 'one student counts once'
    assert_equal :reported, report(2, solution, step: 0), 'another step'
    assert_equal :hidden, report(2, solution)
    assert_nil watched, 'the next viewer gets a new one'
    assert_nil solution.source_fingerprint, 'the new one can take its place'
    assert_equal :ignored, report(3, solution)
  end

  def test_reports_of_a_hidden_video_do_not_count_for_the_next_one
    old = video(1)
    report(1, old)
    report(2, old)
    fresh = video(2)
    assert_equal :reported, report(1, fresh)
    assert_equal 2, watched.id
    assert_equal :hidden, report(3, fresh)
  end

  def test_an_unknown_step_or_reason_is_harmless
    solution = video(1)
    assert_equal :ignored, report(1, solution, step: 2)
    assert_equal :ignored, report(1, solution, step: -1)
    assert_equal :reported, report(1, solution, reason: 'hack')
    assert_equal 'other', Report.rows.first.reason
  end

  def test_the_watched_video_is_found_like_the_app_finds_it
    video(1, schema: 3, fingerprint: 'b' * 64)
    newest = video(2, schema: 3, fingerprint: 'c' * 64)
    exact = video(3)
    assert_equal exact, watched
    assert_equal newest, watched('d' * 64), 'v3 is served for another source too'
    assert_equal newest, watched(nil)
  end

  def test_the_text_of_a_job_counts_as_a_video
    raw = video(1, status: 'raw', json: { 'raw' => "```json\n{\"steps\":[{\"speech_text\":\"Bir\"}]}\n```" })
    assert_equal 1, raw.step_count
    assert_equal 40, video(2, status: 'raw', json: { 'raw' => '{"steps":[{' }).step_count
  end

  def test_first_steps_are_plain_text
    steps = { 'steps' => [
      { 'speech_text' => 'Önce $\\frac{1}{2}$ ile **çarpalım**.' },
      { 'segments' => [{ 'text' => 'Sonra' }, { 'text' => 'x < 3 olur.' }, 'bozuk'] },
      { 'speech_text' => 'Üçüncü adım' },
    ] }
    assert_equal ['Önce 1 bölü 2 ile çarpalım.', 'Sonra x < 3 olur.'], Steps.texts(steps)
    assert_equal 401, Steps.plain('a' * 900).length
    [nil, 'x', [], { 'steps' => 'x' }, { 'raw' => 'Üzgünüm {' }].each { |broken| assert_equal [], Steps.texts(broken) }
  end
end
