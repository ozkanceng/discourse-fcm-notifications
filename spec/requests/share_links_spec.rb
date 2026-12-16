# frozen_string_literal: true
require 'rails_helper'

RSpec.describe DiscourseFcmNotifications::ShareLinksController do
  fab!(:user) { Fabricate(:user) }
  fab!(:topic) { Fabricate(:topic, title: 'Üçgende açılar ve x < 3 sorusu') }
  let(:links) { DiscourseFcmNotifications::ShareLink }
  let(:cover) { File.expand_path('../../public/images/share_cover.png', __dir__) }

  before { SiteSetting.fcm_notifications_enabled = true }

  def share(params)
    sign_in(user)
    post '/sorumatik/share-links.json', params: params
    response.parsed_body['url'].to_s[%r{/v/\w+\z}]
  end

  def picture(path = cover)
    Rack::Test::UploadedFile.new(path, 'image/png')
  end

  def solve(status: 'ready', json: { version: 3, steps: %w[Bir İki Üç].map { |text| { speech_text: "#{text} <b>adım</b>" } } })
    DiscourseFcmNotifications::BlackboardSolution.create!(
      topic_id: topic.id, language: 'tr', schema_version: 3, status: status, generated_by_id: user.id, solution_json: json,
    )
  end

  it 'needs a signed-in user' do
    post '/sorumatik/share-links.json', params: { topic_id: topic.id }
    expect(response.status).to eq(403)
  end

  it 'gives one code per student and question, readable without login' do
    solve
    path = share(topic_id: topic.id)
    expect(share(topic_id: topic.id)).to eq(path)
    sign_out

    get path
    expect(response.status).to eq(200)
    expect(response.media_type).to eq('text/html')
    expect(response.headers['X-Robots-Tag']).to include('noindex')
    expect(response.headers['Cache-Control']).to include('max-age=600', 'public')
    expect(response.body).to include('x &lt; 3', 'Bir &lt;b&gt;adım', 'İki', "sorumatik:/#{path}", 'og:image')
    expect(response.body).not_to include('Üç &lt;b&gt;', '<b>', '<script')

    get "#{path}.json"
    expect(response.parsed_body).to eq('topic_id' => topic.id, 'title' => topic.title)
    get "#{path}/image"
    expect(response.body.b).to eq(File.binread(cover))
  end

  it 'keeps a picture checked by content' do
    path = share(topic_id: topic.id, image: picture)
    expect(links.last.image_type).to eq('image/png')
    get "#{path}/image"
    expect([response.status, response.media_type]).to eq([200, 'image/png'])
    share(topic_id: topic.id, image: picture(__FILE__))
    expect([response.status, response.parsed_body['error']]).to eq([422, 'invalid_image'])
  end

  it 'refuses private questions, restricted categories and deleted topics' do
    group_category = Fabricate(:private_category, group: Fabricate(:group))
    [Fabricate(:private_message_topic, user: user), Fabricate(:topic, category: group_category),
     Fabricate(:topic, visible: false), Fabricate(:topic, deleted_at: Time.zone.now)].each do |closed|
      share(topic_id: closed.id)
      expect(response.status).to eq(403)
    end
    expect(links.count).to eq(0)
  end

  it 'takes the page, the picture and the json down with the topic' do
    path = share(topic_id: topic.id, image: picture)
    topic.trash!
    ['', '.json', '/image'].each do |suffix|
      get "#{path}#{suffix}"
      expect(response.status).to eq(404)
    end
  end

  it 'shares a lesson with the title of the API' do
    allow(DiscourseFcmNotifications::SharedLessons).to receive(:find).and_return('title' => 'Üçgende açılar', 'steps' => %w[Bir İki])
    path = share(lesson_key: 'a' * 64, title: 'Başka bir yazı')
    get "#{path}.json"
    expect(response.parsed_body).to eq('lesson_key' => 'a' * 64, 'title' => 'Üçgende açılar')

    allow(DiscourseFcmNotifications::SharedLessons).to receive(:find).and_raise(Errno::ECONNREFUSED)
    get path
    expect(response.status).to eq(200)
    expect(response.body).to include('Üçgende açılar')
    share(lesson_key: 'b' * 64)
    expect(response.status).to eq(503)

    allow(DiscourseFcmNotifications::SharedLessons).to receive(:find).and_return(nil)
    get path
    expect(response.status).to eq(404)
  end
end
