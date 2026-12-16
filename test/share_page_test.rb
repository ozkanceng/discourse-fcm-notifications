# frozen_string_literal: true
# Standalone unit tests: ruby test/share_page_test.rb
require 'minitest/autorun'
require_relative '../app/services/discourse_fcm_notifications/blackboard_tts_service'
require_relative '../app/services/discourse_fcm_notifications/solution_steps'
require_relative '../app/services/discourse_fcm_notifications/sorumatik_api'
require_relative '../app/services/discourse_fcm_notifications/shared_lessons'
require_relative '../app/services/discourse_fcm_notifications/share_image'
require_relative '../app/services/discourse_fcm_notifications/share_page'

unless String.method_defined?(:blank?)
  class String
    def blank?; strip.empty?; end
  end
end
unless defined?(Discourse)
  module Discourse
    def self.redis; @redis ||= FakeCache.new; end
  end
end
unless defined?(Rails)
  module Rails
    def self.logger; @logger ||= Class.new { def warn(*); end }.new; end
  end
end

class FakeCache < Hash
  alias get []
  def setex(key, _seconds, value); self[key] = value; end
end

class SharePageTest < Minitest::Test
  Page = DiscourseFcmNotifications::SharePage
  Image = DiscourseFcmNotifications::ShareImage
  Lessons = DiscourseFcmNotifications::SharedLessons
  Api = DiscourseFcmNotifications::SorumatikApi

  def setup
    Discourse.redis.clear
  end

  def page(title: 'Üçgende açılar', steps: ['Bir', 'İki'])
    Page.render(title: title, steps: steps, code: 'abc123', url: 'https://sorumatik.co/v/abc123',
                image_url: 'https://sorumatik.co/v/abc123/image?v=1')
  end

  def png(width, height)
    "\x89PNG\r\n\x1A\n".b + [13].pack('N') + 'IHDR' + [width, height].pack('NN') + "\x08\x02\x00\x00\x00".b
  end

  def jpeg(width, height)
    "\xFF\xD8\xFF\xE0".b + [16].pack('n') + "JFIF\0".b + ("\0" * 9) + "\xFF\xC0".b + [17, 8, height, width].pack('nCnn') + ("\0" * 20)
  end

  def with_api(answer)
    Api.singleton_class.send(:alias_method, :real_request, :request)
    Api.define_singleton_method(:request) { |*_args, **_options| answer.call }
    yield
  ensure
    Api.singleton_class.send(:alias_method, :request, :real_request)
  end

  def test_every_value_is_escaped
    html = page(title: '<script>alert(1)</script>"', steps: ['x < 3 & <img src=x onerror=alert(1)>'])
    refute_includes html, '<script'
    refute_includes html, '<img src=x'
    assert_includes html, 'x &lt; 3 &amp; &lt;img'
    assert_includes html, 'content="&lt;script&gt;alert(1)&lt;/script&gt;&quot;"'
  end

  def test_the_page_has_its_card_buttons_and_no_files_of_others
    html = page
    ['property="og:title" content="Üçgende açılar"', 'property="og:image" content="https://sorumatik.co/v/abc123/image?v=1"',
     'property="og:image:width" content="1200"', 'name="robots" content="noindex"', 'href="sorumatik://v/abc123"',
     Page::PLAY_URL, Page::APP_STORE_URL, '<li>Bir</li><li>İki</li>'].each { |part| assert_includes html, part }
    refute_match(/<script|<link|url\(|@import/, html)
    refute_includes page(steps: []), '<ol>'
    assert_includes Page.not_found, 'Bu video artık yok'
  end

  def test_images_are_checked_by_content_and_size
    assert_equal 'image/png', Image.type(png(1200, 630))
    assert_equal 'image/jpeg', Image.type(jpeg(1200, 630))
    [png(630, 1200), jpeg(800, 630), png(1200, 630) + ('x' * Image::MAX_BYTES), 'GIF89a', '<svg/>', '', nil,
     "\xFF\xD8\xFF".b, "\xFF\xD8\xFF\xE0\x00\x00".b + ('x' * 20)].each { |bytes| assert_nil Image.type(bytes) }
    cover = File.binread(File.expand_path('../public/images/share_cover.png', __dir__))
    assert_equal 'image/png', Image.type(cover)
  end

  def test_a_lesson_is_read_once_and_keeps_only_two_steps
    calls = 0
    raw = JSON.generate(steps: %w[Bir İki Üç].map { |text| { speech_text: text } })
    with_api(-> { calls += 1; { 'title' => 'Üçgende açılar', 'raw' => raw } }) do
      2.times { assert_equal({ 'title' => 'Üçgende açılar', 'steps' => %w[Bir İki] }, Lessons.find('a' * 64)) }
    end
    assert_equal 1, calls
    assert_nil Lessons.find('../internal')
  end

  def test_a_removed_lesson_is_gone_and_an_outage_is_not
    with_api(-> { raise Api::RequestError, 404 }) { assert_nil Lessons.find('gone') }
    with_api(-> { raise Api::RequestError, 503 }) do
      assert_raises(Api::RequestError) { Lessons.find('away') }
      assert_equal [], Lessons.list
    end
  end
end
