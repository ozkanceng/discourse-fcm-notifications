# frozen_string_literal: true

module DiscourseFcmNotifications
  # A short code a student shared: a question's video or a ready lesson. The
  # same student and video always get the same code.
  class ShareLink < ActiveRecord::Base
    self.table_name = 'sorumatik_share_links'

    # The picture can be 1 MB and is read only for its own address.
    scope :without_image, -> { select(column_names - ['image']) }

    def self.share!(user_id:, image: nil, image_type: nil, title: nil, **target)
      attempts ||= 0
      link = find_by(user_id: user_id, **target) ||
             new(user_id: user_id, code: SecureRandom.alphanumeric(10), **target)
      link.title = title if title
      link.assign_attributes(image: image, image_type: image_type) if image
      link.save!
      link
    rescue ActiveRecord::RecordNotUnique
      # Shared twice at the same moment.
      (attempts += 1) < 3 ? retry : raise
    end

    def url
      "#{Discourse.base_url}/v/#{code}"
    end

    def image_url
      "#{url}/image?v=#{updated_at.to_i}"
    end
  end
end
