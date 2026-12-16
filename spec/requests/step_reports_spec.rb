# frozen_string_literal: true
require 'rails_helper'

RSpec.describe DiscourseFcmNotifications::StepReportsController do
  fab!(:user) { Fabricate(:user) }
  fab!(:other) { Fabricate(:user) }
  fab!(:admin) { Fabricate(:admin) }
  fab!(:topic) { Fabricate(:topic) }
  let(:path) { "/sorumatik/blackboard-solutions/#{topic.id}/report.json" }
  let(:body) do
    { topic_id: topic.id, step_index: 1, reason: 'wrong_math', language: 'tr', source_fingerprint: 'b' * 64 }
  end
  let(:solutions) { DiscourseFcmNotifications::BlackboardSolution }
  let(:steps) { [1, 2].map { |n| { speech_text: "Adım #{n}", operations: [] } } }
  let!(:solution) do
    solutions.create!(topic_id: topic.id, language: 'tr', schema_version: 5, source_fingerprint: 'b' * 64,
                      status: 'ready', generated_by_id: user.id, solution_json: { schema_version: 5, steps: steps })
  end

  before do
    SiteSetting.fcm_notifications_enabled = true
    topic.upsert_custom_fields('has_blackboard_solution' => true)
  end

  def report_as(reporter, changes = {})
    sign_in(reporter)
    post path, params: body.merge(changes), as: :json
  end

  it 'needs a signed-in user' do
    post path, params: body, as: :json
    expect(response.status).to eq(403)
  end

  it 'hides the video when a second student reports the same step' do
    2.times { report_as(user) }
    expect(response.parsed_body['status']).to eq('reported')
    expect(DiscourseFcmNotifications::StepReport.count).to eq(1)
    expect(solution.reload.status).to eq('ready')

    expect { report_as(other) }.to change { Topic.private_messages_for_user(admin).count }.by(1)
    expect(response.parsed_body['status']).to eq('hidden')
    expect(solution.reload.status).to eq('hidden')
    expect(Topic.find(topic.id).custom_fields['has_blackboard_solution']).to eq(false)
    get "/sorumatik/blackboard-solutions/#{topic.id}", params: { language: 'tr', prompt_version: 7, source_fingerprint: 'b' * 64 }
    expect(response.parsed_body['available']).to eq(false)
    # The next video of the same question can be stored.
    expect(solutions.create!(solution.attributes.except('id').merge('status' => 'ready', 'source_fingerprint' => 'b' * 64))).to be_persisted
  end

  it 'answers 200 for a report that can never count' do
    report_as(user, step_index: 7)
    expect([response.status, response.parsed_body['status']]).to eq([200, 'ignored'])
    report_as(user, source_fingerprint: 'c' * 64)
    expect([response.status, response.parsed_body['status']]).to eq([200, 'ignored'])
    topic.trash!
    report_as(user)
    expect([response.status, response.parsed_body['status']]).to eq([200, 'ignored'])
    expect(DiscourseFcmNotifications::StepReport.count).to eq(0)
  end
end
