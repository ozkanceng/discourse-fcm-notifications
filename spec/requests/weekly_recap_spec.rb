# frozen_string_literal: true
require 'rails_helper'

RSpec.describe 'weekly recap' do
  fab!(:user) { Fabricate(:user) }
  let(:pusher) { DiscourseFcmNotifications::Pusher }
  let(:sunday) { Time.utc(2026, 12, 20, 16, 30) } # 19:30 in Istanbul

  before do
    SiteSetting.fcm_notifications_enabled = true
    SiteSetting.sorumatik_weekly_recap_push_enabled = true
    freeze_time sunday
    user.user_option.update!(timezone: 'Europe/Istanbul')
    allow(DiscourseFcmNotifications::SharedLessons).to receive(:list)
      .and_return([{ 'key' => 'k1', 'title' => 'Üçgende açılar', 'subject' => 'Geometri' }])
  end

  def event(id, type, payload)
    DiscourseFcmNotifications::SorumatikStudyEvent.create!(user_id: user.id, event_id: id, event_type: type, payload: payload,
                                                           occurred_at: 2.days.ago)
  end

  def wrong_answer(id)
    event(id, 'aiQuizAnswer', { count: 1, focus_area: 'Geometri', metadata: { was_correct: false } })
  end

  it 'answers the numbers of the signed-in student' do
    get '/sorumatik/weekly-recap.json'
    expect(response.status).to eq(403)

    sign_in(user)
    wrong_answer('a')
    Fabricate(:topic, user: user, created_at: 1.day.ago)
    Fabricate(:topic, user: user, created_at: 10.days.ago)
    Fabricate(:topic, user: user, created_at: 1.day.ago, tags: [Fabricate(:tag, name: 'video-lesson')])
    get '/sorumatik/weekly-recap.json'
    expect(response.status).to eq(200)
    expect(response.parsed_body).to include(
      'week_start' => '2026-12-14', 'questions' => 1, 'wrong' => 1, 'correct' => 0, 'streak_days' => 2,
      'hardest' => 'Geometri', 'suggested_lesson_key' => 'k1',
    )
  end

  it 'pushes once, and not below three activities' do
    sent = []
    allow(pusher).to receive(:send_notification) { |_, message, **| sent << message; true }
    Discourse.redis.del("sorumatik:smart_recap:#{user.id}:2026-12-20")
    2.times { |number| wrong_answer("e#{number}") }
    Jobs::WeeklySmartRecap.new.execute({})
    expect(sent).to be_empty
    wrong_answer('e3')
    SiteSetting.sorumatik_weekly_recap_push_enabled = false
    Jobs::WeeklySmartRecap.new.execute({})
    expect(sent).to be_empty
    SiteSetting.sorumatik_weekly_recap_push_enabled = true
    2.times { Jobs::WeeklySmartRecap.new.execute({}) }
    expect(sent.map { |message| message[:type] }).to eq(['weekly_recap'])
  end
end
