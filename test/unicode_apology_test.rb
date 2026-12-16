# frozen_string_literal: true
# Standalone unit tests: ruby test/unicode_apology_test.rb
require 'minitest/autorun'
require 'net/https'
require 'rake'

class Object
  def blank?; respond_to?(:empty?) ? empty? : !self; end
  def present?; !blank?; end
  def presence; blank? ? nil : self; end
end
module Discourse
  def self.base_url; 'https://forum.test'; end
end
module SiteSetting
  def self.fcm_notifications_enabled?; true; end
end
module Jobs
  class Base; end
  class << self
    attr_accessor :queued
    def enqueue_in(delay, name, args); queued << [delay, name, args]; end
  end
end
require_relative '../app/services/discourse_fcm_notifications/istanbul_day'
require_relative '../app/services/discourse_fcm_notifications/share_page'
require_relative '../app/services/discourse_fcm_notifications/unicode_apology'
require_relative '../lib/discourse_fcm_notifications/pusher'
require_relative '../app/jobs/regular/unicode_apology_push'

class UnicodeApologyTest < Minitest::Test
  Apology = DiscourseFcmNotifications::UnicodeApology
  Pusher = DiscourseFcmNotifications::Pusher
  Member = Struct.new(:id)
  DAY_START = Time.utc(2026, 12, 28, 7) # 10:00 in Istanbul

  def setup
    Jobs.queued = []
  end

  def clock(now, delay)
    (now + delay + 3 * 3600).strftime('%d %H:%M')
  end

  def test_pushes_are_spread_over_one_day
    delays = Apology.delays(200, DAY_START)
    assert_equal [0, 180], delays.first(2)
    assert_equal '28 19:57', clock(DAY_START, delays.last)
    afternoon = DAY_START + 5 * 3600
    assert_equal '28 15:00', clock(afternoon, Apology.delays(10, afternoon).first)
    assert_equal '28 19:30', clock(afternoon, Apology.delays(10, afternoon).last)
  end

  def test_evening_and_night_start_the_next_morning
    [19.5, 22, 27].each do |hour|
      now = Time.utc(2026, 12, 27, 21) + hour * 3600
      assert_equal '29 10:00', clock(now, Apology.delays(5, now).first)
    end
    assert_empty Apology.delays(0, DAY_START)
  end

  def run_job(now: DAY_START, claimed: Member.new(7), delivered: true, fixed: true)
    sent = []
    unclaimed = []
    Time.stub(:now, now) do
      Apology.stub(:claim, claimed) do
        Apology.stub(:device, { fixed: fixed, platform: 'ios' }) do
          Apology.stub(:unclaim, ->(id) { unclaimed << id }) do
            Pusher.stub(:language_for, 'tr') do
              Pusher.stub(:send_notification, ->(_user, message) { sent << message; delivered }) do
                Jobs::UnicodeApologyPush.new.execute({ user_id: 7 })
              end
            end
          end
        end
      end
    end
    [sent, unclaimed]
  end

  def test_the_text_fits_the_version_of_the_app
    message = run_job.first.first
    assert_equal 'Sorunu çözdük, ilk sorun bizden', message[:title]
    assert_equal 'Adındaki harf yüzünden soru gönderemiyordun. Düzelttik, enerjini doldurduk. Sorunu şimdi çek.', message[:message]
    assert_equal ['open_camera', nil], message.values_at(:type, :deep_link)
    message = run_job(fixed: false).first.first
    assert_equal 'Sorunu çözdük, uygulamayı güncelle', message[:title]
    assert_equal DiscourseFcmNotifications::SharePage::APP_STORE_URL, message[:deep_link]
    assert_equal %w[en es hi id tr], Pusher::UNICODE_APOLOGY_TEXT.keys.sort
    assert(Pusher::UNICODE_APOLOGY_TEXT.values.all? { |text| text.keys == %i[fixed update] && text.values.flatten.none?(&:blank?) })
  end

  def test_told_members_get_nothing_and_an_undelivered_push_can_be_repeated
    assert_equal [[], []], run_job(claimed: nil)
    assert_equal [], run_job.last
    assert_equal [7], run_job(delivered: false).last
  end

  def test_a_late_queue_waits_for_the_morning
    assert_equal [[], []], run_job(now: DAY_START + 11 * 3600)
    delay, name, args = Jobs.queued.first
    assert_equal [:unicode_apology_push, { user_id: 7 }], [name, args]
    assert_includes (13 * 3600)..(14 * 3600), delay
  end

  def test_sending_needs_confirm
    Rake::Task.define_task(:environment)
    load File.expand_path('../lib/tasks/sorumatik_report.rake', __dir__)
    task = Rake::Task['sorumatik:unicode_apology:send']
    started = 0
    Apology.stub(:preview, 'toplam') do
      Apology.stub(:start!, -> { started += 1 }) do
        [nil, '0', 'yes'].each do |value|
          ENV['CONFIRM'] = value
          capture_io { assert_raises(SystemExit) { task.execute } }
        end
        assert_equal 0, started
        ENV['CONFIRM'] = '1'
        capture_io { task.execute }
      end
    end
    assert_equal 1, started
  ensure
    ENV.delete('CONFIRM')
  end

  # Only the rake task may start it.
  def test_nothing_else_starts_it
    root = File.expand_path('..', __dir__)
    callers = Dir["#{root}/{app,lib,config}/**/*.{rb,rake}", "#{root}/plugin.rb"].select { |file| File.read(file, encoding: 'UTF-8').match?(/UnicodeApology\.start!/) }
    assert_equal ['sorumatik_report.rake'], callers.map { |file| File.basename(file) }
    refute_match(/Scheduled|every /, File.read("#{root}/app/jobs/regular/unicode_apology_push.rb"))
  end
end
