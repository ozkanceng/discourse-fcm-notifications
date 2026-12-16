# frozen_string_literal: true
# Standalone unit tests: ruby test/photo_drops_test.rb
require 'minitest/autorun'
require 'yaml'
require_relative '../app/services/discourse_fcm_notifications/photo_drops'

class PhotoDropsTest < Minitest::Test
  Drops = DiscourseFcmNotifications::PhotoDrops
  NOON = Time.utc(2026, 12, 17, 9)

  def test_a_member_is_lost_when_no_upload_led_to_a_post_in_ten_minutes
    uploads = [[1, NOON], [2, NOON], [3, NOON], [3, NOON + 3_000], [4, NOON]]
    posts = [[1, NOON + 5], [2, NOON + 601], [3, NOON + 3_010], [4, NOON - 5], [9, NOON]]
    assert_equal({ uploaded: 4, lost: 2 }, Drops.count(uploads, posts))
    assert_equal({ uploaded: 0, lost: 0 }, Drops.count([], posts))
  end

  def test_alarm_needs_more_than_ten_percent_and_five_people
    assert Drops.alarm?({ uploaded: 49, lost: 5 })
    refute Drops.alarm?({ uploaded: 50, lost: 5 })
    refute Drops.alarm?({ uploaded: 4, lost: 4 })
    refute Drops.alarm?({ uploaded: 0, lost: 0 })
  end

  # A lone % breaks the message when it is filled in.
  def test_every_admin_message_has_three_locales_and_escaped_percent_signs
    texts = %w[en tr tr_TR].map do |locale|
      YAML.load_file(File.expand_path("../config/locales/server.#{locale}.yml", __dir__))[locale]['system_messages']
    end
    assert_equal 1, texts.map { |messages| messages.keys.sort }.uniq.size
    texts.flat_map(&:values).each do |message|
      %w[title subject_template text_body_template].each do |part|
        refute_match(/%/, message.fetch(part).gsub('%%', '').gsub(/%\{\w+\}/, ''))
      end
    end
  end
end
