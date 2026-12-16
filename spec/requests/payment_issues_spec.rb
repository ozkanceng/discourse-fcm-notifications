# frozen_string_literal: true
require 'rails_helper'

RSpec.describe DiscourseFcmNotifications::PaymentIssuesController do
  fab!(:user) { Fabricate(:user) }
  let(:path) { '/sorumatik/payment-issues' }
  let(:headers) { { 'X-Sorumatik-Service-Token' => 'service-token' } }

  before do
    SiteSetting.fcm_notifications_enabled = true
    allow(DiscourseFcmNotifications::SorumatikApi).to receive(:configured?).and_return(true)
    allow(SiteSetting).to receive(:sorumatik_api_service_token).and_return('service-token')
    Discourse.redis.del("sorumatik:payment_issue_push:#{user.id}:android")
  end

  it 'refuses a wrong service token' do
    post path, params: { user_id: user.id, platform: 'android' }, headers: { 'X-Sorumatik-Service-Token' => 'nope' }
    expect(response.status).to eq(403)
  end

  it 'starts one series of pushes' do
    expect_enqueued_with(job: :payment_issue_push, args: { user_id: user.id, platform: 'android', round: 1 }) do
      post path, params: { user_id: user.id, platform: 'android' }, headers: headers
    end
    expect(response.status).to eq(202)
    post path, params: { user_id: user.id, platform: 'android' }, headers: headers
    expect(response.parsed_body['status']).to eq('known')
  end

  it 'refuses an unknown store' do
    post path, params: { user_id: user.id, platform: 'web' }, headers: headers
    expect(response.status).to eq(422)
  end
end
