# frozen_string_literal: true
# Standalone unit tests: ruby test/payment_issue_push_test.rb
require 'minitest/autorun'
require 'net/https'

class Object
  def blank?; respond_to?(:empty?) ? empty? : !self; end
  def present?; !blank?; end
  def presence; blank? ? nil : self; end
end
class FakeRedis
  def initialize; @data = {}; end
  def set(key, value, nx:, ex:)
    raise 'no expiry' unless ex.positive?
    return nil if nx && @data.key?(key)
    @data[key] = value
    true
  end
end
module Discourse
  class << self
    attr_accessor :redis
    def base_url; 'https://forum.test'; end
  end
end
module SiteSetting
  class << self
    attr_accessor :fcm_notifications_enabled, :sorumatik_payment_push_enabled
    def fcm_notifications_enabled?; fcm_notifications_enabled; end
    def default_locale; 'tr'; end
  end
end
# Discourse hands jobs a hash with string keys that also answers to symbols.
class JobArgs
  def initialize(args); @args = args.transform_keys(&:to_s); end
  def [](key); @args[key.to_s]; end
end
User = Struct.new(:id, :effective_locale) do
  def user_option; nil; end
  class << self
    attr_accessor :all
    def find_by(id:); all.find { |user| user.id == id }; end
  end
end
module Jobs
  class Base; end
  class << self
    attr_accessor :queued
    def enqueue_in(delay, name, args); queued << [delay.to_i, name, args]; end
  end
end
module DiscourseFcmNotifications
  module SorumatikApi
    class << self
      attr_accessor :answer
      def payment_issue(_user_id); answer.is_a?(Exception) ? raise(answer) : answer; end
    end
  end
end
require_relative '../app/services/discourse_fcm_notifications/istanbul_day'
require_relative '../app/services/discourse_fcm_notifications/payment_issue_schedule'
require_relative '../lib/discourse_fcm_notifications/pusher'
require_relative '../app/jobs/regular/payment_issue_push'

class PaymentIssuePushTest < Minitest::Test
  Schedule = DiscourseFcmNotifications::PaymentIssueSchedule
  Pusher = DiscourseFcmNotifications::Pusher
  Api = DiscourseFcmNotifications::SorumatikApi
  NOON = Time.utc(2026, 12, 17, 9) # 12:00 in Istanbul

  def setup
    Discourse.redis = FakeRedis.new
    SiteSetting.fcm_notifications_enabled = true
    SiteSetting.sorumatik_payment_push_enabled = true
    User.all = [User.new(7, 'tr')]
    Jobs.queued = []
    Api.answer = 'android'
  end

  def run_job(round: 1, platform: 'android', at: NOON)
    sent = []
    Time.stub(:now, at) do
      Pusher.stub(:send_notification, ->(user, message, **options) { sent << [user.id, message, options]; true }) do
        Jobs::PaymentIssuePush.new.execute(JobArgs.new(user_id: 7, platform: platform, round: round))
      end
    end
    sent
  end

  def test_pushes_only_between_ten_and_nine_in_istanbul
    assert_equal 0, Schedule.wait(Time.utc(2026, 12, 17, 7)) # 10:00
    assert_equal 0, Schedule.wait(Time.utc(2026, 12, 17, 17, 59, 59)) # 20:59:59
    assert_equal 13 * 3600, Schedule.wait(Time.utc(2026, 12, 17, 18)) # 21:00
    assert_equal 9 * 3600 + 1800, Schedule.wait(Time.utc(2026, 12, 17, 21, 30)) # 00:30
    assert_equal 1, Schedule.wait(Time.utc(2026, 12, 17, 6, 59, 59)) # 09:59:59
  end

  def test_one_report_starts_one_series
    Time.stub(:now, NOON) do
      assert Jobs::PaymentIssuePush.start(7, 'android')
      refute Jobs::PaymentIssuePush.start(7, 'android')
    end
    assert_equal [[0, :payment_issue_push, { user_id: 7, platform: 'android', round: 1 }]], Jobs.queued
  end

  def test_first_push_opens_the_store_and_plans_the_second
    sent = run_job
    assert_equal 1, sent.size
    _, message, options = sent.first
    assert_equal "PRO'n durdu", message[:title]
    assert_equal 'https://play.google.com/store/account/subscriptions?sku=sorumatik_app&package=com.sorumatik', message[:deep_link]
    assert options[:raise_on_transient]
    assert_equal [[2 * 86_400, :payment_issue_push, { user_id: 7, platform: 'android', round: 2 }]], Jobs.queued
  end

  def test_second_push_is_the_last
    assert_equal 1, run_job(round: 2).size
    assert_empty Jobs.queued
  end

  def test_nothing_after_the_payment_worked
    Api.answer = nil
    assert_empty run_job
    assert_empty Jobs.queued
  end

  def test_no_push_on_a_guess_when_the_api_is_down
    Api.answer = RuntimeError.new('Sorumatik API 503')
    assert_raises(RuntimeError) { run_job }
    assert_empty Jobs.queued
  end

  def test_a_late_queue_waits_for_the_morning
    assert_empty run_job(round: 2, at: Time.utc(2026, 12, 17, 22))
    assert_equal [[9 * 3600, :payment_issue_push, { user_id: 7, platform: 'android', round: 2 }]], Jobs.queued
  end

  def test_switch_and_user_preference_stop_it
    SiteSetting.sorumatik_payment_push_enabled = false
    assert_empty run_job
    SiteSetting.sorumatik_payment_push_enabled = true
    Pusher.stub(:push_disabled_by_user?, true) { assert_empty run_job }
    User.all = []
    assert_empty run_job
  end

  def test_every_language_has_both_lines_and_ios_opens_the_app_store
    assert_equal %w[en es hi id tr], Pusher::PAYMENT_ISSUE_TEXT.keys.sort
    assert(Pusher::PAYMENT_ISSUE_TEXT.values.all? { |lines| lines.size == 2 && lines.none?(&:blank?) })
    Api.answer = 'ios'
    User.all = [User.new(7, 'pt_BR')]
    message = run_job(platform: 'ios').first[1]
    assert_equal 'Your PRO is paused', message[:title]
    assert_equal 'https://apps.apple.com/account/billing', message[:deep_link]
  end
end
