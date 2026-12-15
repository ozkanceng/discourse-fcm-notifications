# frozen_string_literal: true
require 'rails_helper'

RSpec.describe DiscourseFcmNotifications::AccountController do
  fab!(:user) { Fabricate(:user) }
  let(:api) { DiscourseFcmNotifications::SorumatikApi }
  let(:delete_path) { "/internal/v1/sorumatik/accounts/#{user.id}/delete" }

  before do
    allow(api).to receive(:configured?).and_return(true)
    allow(api).to receive(:request).and_return({ 'status' => 'deleted', 'other_apps' => false })
  end

  it 'needs a signed-in user' do
    get '/sorumatik/account.json'
    expect(response.status).to eq(403)
  end

  describe 'GET /sorumatik/account' do
    before { sign_in(user) }

    it 'tells the app whether Koçluk uses the account' do
      allow(api).to receive(:request).with(:get, "/internal/v1/sorumatik/accounts/#{user.id}")
        .and_return({ 'known' => true, 'other_apps' => true })
      get '/sorumatik/account.json'
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include('username' => user.username, 'can_delete' => true, 'other_apps' => true)
    end

    it 'returns null when the API cannot tell' do
      allow(api).to receive(:request).and_raise('Sorumatik API 502')
      get '/sorumatik/account.json'
      expect(response.parsed_body['other_apps']).to be_nil
    end
  end

  describe 'POST /sorumatik/account/delete' do
    before { sign_in(user) }

    it 'refuses a wrong username and keeps the account' do
      post '/sorumatik/account/delete.json', params: { username: 'someone-else' }
      expect(response.status).to eq(422)
      expect(User.exists?(user.id)).to eq(true)
      expect(api).not_to have_received(:request)
    end

    it 'keeps the forum account when the API delete fails' do
      allow(api).to receive(:request).with(:post, delete_path, timeout: 15).and_raise('Sorumatik API 500')
      post '/sorumatik/account/delete.json', params: { username: user.username }
      expect(response.status).to eq(503)
      expect(response.parsed_body['retryable']).to eq(true)
      expect(User.exists?(user.id)).to eq(true)
    end

    it 'destroys an account without posts and its plugin data' do
      DiscourseFcmNotifications::DeviceToken.create!(user_id: user.id, token: 'fcm-token-1', platform: 'android',
                                                       last_seen_at: Time.zone.now)
      UserCustomField.create!(user_id: user.id, name: DiscourseFcmNotifications::PLUGIN_NAME, value: '{}')

      post '/sorumatik/account/delete.json', params: { username: user.username.upcase }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include('status' => 'deleted', 'mode' => 'destroyed')
      expect(api).to have_received(:request).with(:post, delete_path, timeout: 15)
      expect(User.exists?(user.id)).to eq(false)
      expect(DiscourseFcmNotifications::DeviceToken.where(user_id: user.id)).to be_empty
    end

    it 'anonymizes an account with posts and queues its topics when asked' do
      topic = Fabricate(:topic, user: user)
      Fabricate(:post, topic: topic, user: user)
      old_username = user.username

      expect_enqueued_with(job: :sorumatik_delete_user_topics, args: { user_id: user.id, topic_ids: [topic.id] }) do
        post '/sorumatik/account/delete.json', params: { username: old_username, delete_topics: 'true' }
      end
      expect(response.parsed_body).to include('mode' => 'anonymized', 'topics_queued' => 1)
      expect(user.reload.username).not_to eq(old_username)
      expect(UserApiKey.where(user_id: user.id)).to be_empty
    end

    it 'keeps topics when not asked' do
      Fabricate(:post, topic: Fabricate(:topic, user: user), user: user)
      post '/sorumatik/account/delete.json', params: { username: user.username }
      expect(response.parsed_body).to include('mode' => 'anonymized', 'topics_queued' => 0)
      expect(job_enqueued?(job: :sorumatik_delete_user_topics)).to eq(false)
    end

    it 'refuses staff accounts' do
      admin = Fabricate(:admin)
      sign_in(admin)
      post '/sorumatik/account/delete.json', params: { username: admin.username }
      expect(response.status).to eq(403)
      expect(User.exists?(admin.id)).to eq(true)
    end
  end
end

RSpec.describe Jobs::SorumatikDeleteUserTopics do
  fab!(:user) { Fabricate(:user) }
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:first_post) { Fabricate(:post, topic: topic, user: user) }
  fab!(:other_topic) { Fabricate(:topic) }

  it "deletes only the user's own topics" do
    Fabricate(:post, topic: other_topic)
    described_class.new.execute(user_id: user.id, topic_ids: [topic.id, other_topic.id])
    expect(topic.reload.deleted_at).to be_present
    expect(other_topic.reload.deleted_at).to be_nil
  end
end

RSpec.describe DiscourseFcmNotifications::AppleRevoke do
  fab!(:user) { Fabricate(:user) }
  let(:key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:settings) do
    Struct.new(:apple_client_id, :apple_team_id, :apple_key_id, :apple_pem).new('co.sorumatik', 'TEAM', 'KEY', key.to_pem)
  end

  it 'skips users without an Apple account' do
    expect(described_class.revoke(user, site_setting: settings)).to eq(:not_linked)
  end

  context 'with a linked Apple account' do
    before do
      UserAssociatedAccount.create!(user: user, provider_name: 'apple', provider_uid: 'apple-uid',
                                    credentials: { 'refresh_token' => 'r-token' })
    end

    it 'sends the refresh token to Apple' do
      sent = nil
      result = described_class.revoke(user, site_setting: settings, transport: ->(form) { sent = form; '200' })
      expect(result).to eq(:revoked)
      expect(sent).to include(client_id: 'co.sorumatik', token: 'r-token', token_type_hint: 'refresh_token')
      expect(sent[:client_secret].split('.').size).to eq(3)
    end

    it 'goes on when the Apple settings are missing' do
      expect(described_class.revoke(user, site_setting: Struct.new(:title).new('x'))).to eq(:not_configured)
    end

    it 'reports a failed call without raising' do
      expect(described_class.revoke(user, site_setting: settings, transport: ->(_) { '400' })).to eq(:failed)
    end
  end
end
