# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Jobs::UnicodeApologyPush do
  let(:apology) { DiscourseFcmNotifications::UnicodeApology }
  let(:tokens) { DiscourseFcmNotifications::DeviceToken }
  let(:sent) { [] }
  let!(:member) { named('Şule_1') }

  before do
    SiteSetting.fcm_notifications_enabled = true
    freeze_time Time.utc(2026, 12, 28, 9)
    allow(DiscourseFcmNotifications::Pusher).to receive(:send_notification) { |_, message, **| sent << message; true }
  end

  def named(username, created_at: Time.utc(2026, 11, 20), device: true)
    SiteSetting.unicode_usernames = true
    Fabricate(:user, username: username, created_at: created_at).tap do |user|
      tokens.register!(user, "token-#{user.id}", platform: 'android') if device
    end
  end

  it 'finds only new members with such a name and no topic' do
    named('Ayse_2')
    named('Çağla_3', created_at: Time.utc(2026, 10, 28, 20))
    named('Işık_4', device: false)
    asked = named('Gökçe_5')
    Fabricate(:topic, user: asked).trash!
    expect(apology.members.pluck(:username)).to contain_exactly('Şule_1', 'Işık_4')
    expect(apology.waiting.pluck(:id)).to eq([member.id])
    expect(apology.preview).not_to include('Şule', 'Işık')
  end

  it 'tells each member once for ever' do
    2.times { described_class.new.execute(user_id: member.id) }
    expect(sent.size).to eq(1)
    expect(sent.first[:deep_link]).to include('play.google.com')
    expect(apology.waiting).to be_empty
  end

  it 'knows the version from the last seen phone' do
    tokens.register!(member, 'token-new', device_id: 'new', platform: 'ios', app_build: '294')
    tokens.where(token: "token-#{member.id}").update_all(last_seen_at: 1.day.ago)
    described_class.new.execute(user_id: member.id)
    expect(sent.first[:type]).to eq('open_camera')
  end

  it 'skips a member who asked a question before the push' do
    Fabricate(:topic, user: member)
    described_class.new.execute(user_id: member.id)
    expect(sent).to be_empty
  end
end
