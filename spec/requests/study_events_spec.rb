# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'study events and AI budget alerts' do
  fab!(:user) { Fabricate(:user) }
  fab!(:admin) { Fabricate(:admin) }
  let(:events) { DiscourseFcmNotifications::SorumatikStudyEvent }

  before { SiteSetting.fcm_notifications_enabled = true }

  it 'stores each event once, also without a time' do
    sign_in(user)
    sent = [{ id: 'a', type: 'video_step', metadata: { step: 2, note: 'free text here' } },
            { id: 'a', type: 'video_step' }, { id: 'b', type: 'unknown' }]
    post '/sorumatik/study-events/batch.json', params: { events: sent }, as: :json
    expect(response.parsed_body['accepted']).to eq(1)
    expect(events.find_by(user_id: user.id).payload).to eq('step' => 2)
    post '/sorumatik/study-events/batch.json', params: { events: sent }, as: :json
    expect(response.parsed_body['accepted']).to eq(0)
  end

  it 'deletes events after 180 days' do
    [181, 179].each do |days|
      events.create!(user_id: user.id, event_id: "d#{days}", event_type: 'appOpened', payload: {}, occurred_at: days.days.ago)
    end
    Jobs::PurgeStudyEvents.new.execute({})
    expect(events.pluck(:event_id)).to eq(['d179'])
  end

  it 'tells the admins once per month and level' do
    allow(DiscourseFcmNotifications::SorumatikApi).to receive(:configured?).and_return(true)
    allow(SiteSetting).to receive(:sorumatik_api_service_token).and_return('service-token')
    Discourse.redis.del('sorumatik:ai_budget_alert:2026-12:80')
    body = { month: '2026-12', level: 80, spent: 401.5, limit: 500 }
    post '/sorumatik/ai-budget-alerts', params: body
    expect(response.status).to eq(403)
    headers = { 'X-Sorumatik-Service-Token' => 'service-token' }
    expect { post '/sorumatik/ai-budget-alerts', params: body, headers: headers }
      .to change { Topic.private_messages_for_user(admin).count }.by(1)
    expect { post '/sorumatik/ai-budget-alerts', params: body, headers: headers }
      .not_to change { Topic.private_messages_for_user(admin).count }
    post '/sorumatik/ai-budget-alerts', params: body.merge(level: 50), headers: headers
    expect(response.status).to eq(422)
  end
end
