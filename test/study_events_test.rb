# frozen_string_literal: true
# Standalone unit tests: ruby test/study_events_test.rb
require 'minitest/autorun'
require 'time'

class Time
  def self.zone; Zone; end
  module Zone
    def self.parse(value)
      raise TypeError if value.nil?
      value.empty? ? nil : Time.parse(value)
    end
  end
end
class Hash
  def except(*keys); reject { |key, _| keys.include?(key) }; end unless method_defined?(:except)
end
require_relative '../app/services/discourse_fcm_notifications/istanbul_day'
require_relative '../app/services/discourse_fcm_notifications/study_event_intake'
require_relative '../app/services/discourse_fcm_notifications/weekly_report'

class StudyEventsTest < Minitest::Test
  Intake = DiscourseFcmNotifications::StudyEventIntake
  Report = DiscourseFcmNotifications::WeeklyReport
  NOW = Time.utc(2026, 12, 17, 9)

  def event(type, time: '2026-12-17T08:00:00Z', **rest)
    { 'id' => 'e1', 'type' => type, 'occurred_at' => time }.merge(rest.transform_keys(&:to_s))
  end

  def test_study_events_of_todays_app_are_kept_as_sent
    sent = event('aiQuizAnswer', count: 1, metadata: { 'correct' => true }, focus_area: 'Matematik', module_type: nil)
    row = Intake.normalize(sent, now: NOW)
    assert_equal sent, row[:payload]
    assert_equal ['e1', 'aiQuizAnswer', Time.utc(2026, 12, 17, 8)], row.values_at(:event_id, :event_type, :occurred_at)
  end

  def test_funnel_events_keep_only_listed_codes
    row = Intake.normalize(event('question_submit_error', focus_area: 'x', metadata: {
      'kind' => 'network', 'step' => 2, 'code' => 'Hata: Ali Veli sordu', 'question' => '2x+3=7', 'email' => 'a@b.c',
    }), now: NOW)
    assert_equal({ 'kind' => 'network', 'step' => 2 }, row[:payload])
    assert_equal({}, Intake.normalize(event('first_open', metadata: 'text'), now: NOW)[:payload])
  end

  def test_unknown_or_broken_events_are_skipped
    [nil, 'text', {}, event('hack'), event('appOpened').merge('id' => ''), event('appOpened').merge('id' => 'x' * 101),
     event('appOpened', time: '2026-05-01T00:00:00Z')].each { |sent| assert_nil Intake.normalize(sent, now: NOW) }
  end

  def test_a_missing_or_wrong_time_is_now
    [nil, '', 'yesterday', '2031-01-01T00:00:00Z'].each do |time|
      assert_equal NOW, Intake.normalize(event('appOpened', time: time), now: NOW)[:occurred_at]
    end
    local = Intake.normalize(event('appOpened', time: '2026-12-17T12:00:00Z'), now: NOW)
    assert_equal Time.utc(2026, 12, 17, 12), local[:occurred_at]
  end

  def test_a_huge_event_loses_its_details_not_its_count
    row = Intake.normalize(event('aiExamQuestion', metadata: { 'text' => 'x' * 9_000 }), now: NOW)
    assert_equal %w[id type occurred_at], row[:payload].keys
    assert_nil Intake.normalize(event('aiExamQuestion', focus_area: 'x' * 9_000), now: NOW)
  end

  def line(minute, ip, status, agent: 'Dart/3.10 (dart:io)')
    %([17/Dec/2026:08:#{format('%02d', minute)}:00 +0000] "sorumatik.co" #{ip} "POST /posts.json HTTP/1.1" "#{agent}" "posts/create" #{status} 99 "-")
  end

  def test_lost_sends_are_refusals_without_a_later_success
    lines = [line(1, 'a', 422), line(1, 'b', 429), line(2, 'a', 200), line(5, 'c', 422), line(6, 'd', 200),
             line(6, 'e', 422, agent: 'Mozilla/5.0'), 'GET /latest.json', line(20, 'b', 200)]
    assert_equal({ lost: 2, accepted: 3 }, Report.lost_sends(lines, since: NOW - 86_400))
    assert_equal({ lost: 0, accepted: 0 }, Report.lost_sends(lines, since: NOW))
  end

  def test_a_retry_in_the_same_second_is_not_lost
    assert_equal({ lost: 0, accepted: 1 }, Report.lost_sends([line(1, 'a', 422), line(1, 'a', 200)], since: NOW - 86_400))
    # The accepted send came first, so it does not answer the refused one.
    assert_equal({ lost: 1, accepted: 1 }, Report.lost_sends([line(1, 'a', 200), line(1, 'a', 422)], since: NOW - 86_400))
  end

  def test_one_person_trying_again_and_again_is_one_loss
    lines = [line(1, 'a', 422), line(1, 'a', 422), line(9, 'a', 429), line(40, 'a', 422), line(2, 'b', 422)]
    assert_equal({ lost: 3, accepted: 0 }, Report.lost_sends(lines, since: NOW - 86_400))
  end

  def data(**changes)
    { days: 7, since: NOW - 7 * 86_400, now: NOW, new_members: 84, cohort: { size: 80, asked: 40, next_day: 16, first_week: 24 },
      answers: { failed: 3, total: 800 }, sends: { lost: 5, accepted: 700 }, videos: { count: 60, users: 30 },
      events: { 'video_finished' => [12, 9] },
      api: { 'cost' => { 'try' => 1234.6, 'features' => { 'ocr' => { 'count' => 5, 'try' => 1 }, 'ask_question' => { 'count' => 800, 'try' => 1200 } } },
             'budget' => { 'month' => '2026-12', 'limit' => 500, 'spent' => 12.4 },
             'payments' => { 'failed' => 4, 'recovered' => 1 } } }.merge(changes)
  end

  def test_report_shows_each_target_next_to_the_start_value
    text = Report.render(data)
    assert_includes text, 'Sorumatik raporu: 10.12.2026 – 17.12.2026 (7 gün)'
    assert_match(/Soru soran yeni üye\*\s+%50 \(40\/80\)\s+%49\s+%70–75/, text)
    assert_match(/Cevapsız kalan soru\s+%0,4 \(3\/800\)\s+%3,8\s+%1 altı/, text)
    assert_match(/Ödemesini düzelten \(Play\)\s+1\/4\s+6\/34/, text)
    assert_includes text, '₺1.235'
    assert_operator text.index('ask_question'), :<, text.index('ocr')
    assert_includes text, 'video_finished: 12 kez, 9 kişi'
  end

  def test_report_says_what_could_not_be_measured
    text = Report.render(data(api: nil, sends: nil, events: {}, cohort: { size: 0, asked: 0, next_day: 0, first_week: 0 }))
    assert_equal 3, text.scan('ölçülemedi').size
    assert_includes text, 'veri yok'
    assert_includes text, 'API cevap vermedi'
  end
end
