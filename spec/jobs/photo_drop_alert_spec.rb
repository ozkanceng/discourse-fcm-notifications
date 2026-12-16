# frozen_string_literal: true
require 'rails_helper'

RSpec.describe Jobs::PhotoDropAlert do
  fab!(:admin) { Fabricate(:admin) }
  let(:key) { "sorumatik:photo_drop_alert:#{DiscourseFcmNotifications::IstanbulDay.key}:#{admin.id}" }

  before { Discourse.redis.del(key) }

  def upload_by(user, at:, post: false)
    client = UserApiKeyClient.create!(application_name: 'Sorumatik', client_id: SecureRandom.hex)
    Fabricate(:user_api_key, user: user, client: client)
    Fabricate(:upload, user: user, extension: 'jpg', created_at: at)
    Fabricate(:post, user: user, created_at: at + 5) if post
  end

  it 'tells each admin once a day, in totals' do
    6.times { upload_by(Fabricate(:user), at: 2.hours.ago) }
    upload_by(Fabricate(:user), at: 2.hours.ago, post: true)
    expect(DiscourseFcmNotifications::PhotoDrops.last_day).to eq(uploaded: 7, lost: 6)
    expect { 2.times { described_class.new.execute({}) } }
      .to change { Topic.private_messages_for_user(admin).count }.by(1)
    expect(Topic.private_messages_for_user(admin).last.first_post.raw).to include('6', '7')
  end

  it 'ignores photos of the last ten minutes and avatars' do
    6.times { upload_by(Fabricate(:user), at: 2.minutes.ago) }
    upload_by(owner = Fabricate(:user), at: 2.hours.ago)
    owner.create_user_avatar unless owner.user_avatar
    owner.user_avatar.update!(custom_upload_id: Upload.where(user_id: owner.id).pick(:id))
    expect(DiscourseFcmNotifications::PhotoDrops.last_day).to eq(uploaded: 0, lost: 0)
  end
end
