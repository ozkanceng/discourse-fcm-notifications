# frozen_string_literal: true
# Standalone unit tests: ruby test/weekly_recap_test.rb
require 'minitest/autorun'
require 'net/https'

class Object
  def blank?; respond_to?(:empty?) ? empty? : !self; end
  def present?; !blank?; end
  def presence; blank? ? nil : self; end
end
class String
  def truncate(length); size > length ? "#{self[0, length - 3]}..." : self; end
end
module Discourse
  def self.base_url; 'https://forum.test'; end
end
require_relative '../app/services/discourse_fcm_notifications/istanbul_day'
require_relative '../app/services/discourse_fcm_notifications/study_event_intake'
require_relative '../app/services/discourse_fcm_notifications/weekly_recap'
require_relative '../lib/discourse_fcm_notifications/pusher'

class WeeklyRecapTest < Minitest::Test
  Recap = DiscourseFcmNotifications::WeeklyRecap
  Pusher = DiscourseFcmNotifications::Pusher
  MONDAY = Date.new(2026, 12, 14)
  SUNDAY = Date.new(2026, 12, 20)
  LESSONS = [{ 'key' => 'a', 'title' => 'Üçgende Açılar', 'subject' => 'Geometri' },
             { 'key' => 'b', 'title' => 'Çember', 'subject' => 'Geometri' },
             { 'key' => 'c', 'title' => 'Kuvvet', 'subject' => 'Fizik' }].freeze

  def at(day, hour = 12)
    Time.utc(2026, 12, day, hour)
  end

  def quiz(day, correct, area: 'Geometri', count: 1)
    ['aiQuizAnswer', at(day), { 'count' => count, 'focus_area' => area, 'metadata' => { 'was_correct' => correct } }]
  end

  def build(events: [], questions: [], lessons: LESSONS, today: SUNDAY)
    Recap.build(start: Recap.week_start(today), today: today, events: events, questions: questions, lessons: lessons)
  end

  def test_sunday_shows_its_own_week_and_other_days_the_last_one
    assert_equal MONDAY, Recap.week_start(SUNDAY)
    assert_equal MONDAY, Recap.week_start(SUNDAY + 1)
    assert_equal MONDAY, Recap.week_start(SUNDAY + 6)
    assert_equal MONDAY + 7, Recap.week_start(SUNDAY + 7)
  end

  def test_counts_only_the_week
    events = [quiz(14, true), quiz(15, false, count: 2), quiz(13, false),
              ['aiExamQuestion', at(16), { 'focus_area' => 'Kuvvet', 'metadata' => { 'correct' => 6, 'mistakes' => 1 } }],
              ['video_finished', at(16), { 'step' => 5 }], ['topicCreated', at(16), { 'focus_area' => 'Kimya' }], ['x', at(16), nil]]
    recap = build(events: events, questions: [at(14), at(16), at(1)])
    assert_equal '2026-12-14', recap[:week_start]
    assert_equal [2, 1, 7, 3], recap.values_at(:questions, :videos, :correct, :wrong)
    assert_equal 7, recap[:activities], 'the created topic is counted as the question'
    assert_equal [{ name: 'Kuvvet', count: 7, subject: 'Fizik' }, { name: 'Geometri', count: 3, subject: nil },
                  { name: 'Kimya', count: 1, subject: nil }], recap[:topics]
    assert_equal 'Geometri', recap[:hardest]
    assert_includes %w[a b], recap[:suggested_lesson_key]
  end

  def test_the_day_is_the_one_in_istanbul
    # 22:30 UTC on Sunday the 13th is Monday in Istanbul; study events are local already.
    assert_equal 1, build(questions: [at(13, 22)])[:questions]
    assert_equal 0, build(events: [quiz(13, true)].map { |type, _, data| [type, at(13, 22), data] })[:correct]
    assert_equal 1, build(events: [['video_finished', at(13, 22), {}]])[:videos]
  end

  def test_streak_ends_today_or_yesterday
    assert_equal 3, build(events: [quiz(18, true), quiz(19, true), quiz(20, true), quiz(16, true)])[:streak_days]
    assert_equal 2, build(events: [quiz(18, true), quiz(19, true)])[:streak_days]
    assert_equal 0, build(events: [quiz(17, true)])[:streak_days]
  end

  def test_lesson_by_title_in_turkish_letters_or_by_subject_or_none
    assert_equal 'a', build(events: [quiz(15, false, area: 'ÜÇGENDE AÇILAR')])[:suggested_lesson_key]
    assert_equal 'c', build(events: [quiz(15, true, area: 'FİZİK')])[:suggested_lesson_key]
    assert_nil build(events: [quiz(15, false, area: 'Tarih')])[:suggested_lesson_key]
    assert_nil build(events: [quiz(15, false)], lessons: [])[:suggested_lesson_key]
  end

  def test_an_empty_week
    recap = build
    assert_equal [0, 0, 0, [], nil, nil], recap.values_at(:activities, :questions, :streak_days, :topics, :hardest, :suggested_lesson_key)
  end

  def push(recap, language: 'tr')
    sent = nil
    Pusher.stub(:language_for, language) do
      Pusher.stub(:send_notification, ->(_user, message) { sent = message }) { Pusher.push_weekly_recap(Object.new, recap) }
    end
    sent
  end

  def test_push_text_has_only_what_is_known
    recap = { questions: 6, activities: 9, hardest: 'Yüzde %20 sorular', suggested_lesson_title: 'Üçgende açılar' }
    message = push(recap)
    assert_equal 'Bu hafta 6 soru sordun. En çok zorlandığın konu: Yüzde %20 sorular. Önerilen ders: Üçgende açılar.', message[:message]
    assert_equal 'Bu hafta 9 çalışma yaptın.', push({ questions: 0, activities: 9 })[:message]
    data = Pusher.build_message('token', message)[:data]
    assert_equal %w[weekly_recap smart_recap], data.values_at('type', 'action')
    Pusher::WEEKLY_RECAP_TEXT.each_key { |language| assert_includes push(recap, language: language)[:message], '6' }
    assert_equal 'Your weekly summary is ready', push(recap, language: 'pt_BR')[:title]
  end
end
