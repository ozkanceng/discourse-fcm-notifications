# frozen_string_literal: true

module DiscourseFcmNotifications
  # Members who uploaded a photo but wrote no topic or post in the next 10
  # minutes. The app uploads the photo right before it sends the question, so
  # many of them mean that sending is broken.
  module PhotoDrops
    WINDOW_SECONDS = 86_400
    POST_SECONDS = 600
    MIN_PEOPLE = 5
    MAX_PERCENT = 10
    PROFILE = %w[User UserAssociatedAccount UserAvatar UserProfile].freeze
    IMAGES = %w[jpg jpeg png webp heic heif].freeze

    module_function

    # { uploaded:, lost: } of the last 24 hours whose 10 minutes are over.
    def last_day(now = Time.now)
      to = now - POST_SECONDS
      from = to - WINDOW_SECONDS
      uploads = Upload.where(user_id: WeeklyReport.app_user_ids, extension: IMAGES, created_at: from..to)
                      .where('uploads.user_id > 0').where.not(id: avatar_ids(:custom_upload_id))
                      .where.not(id: avatar_ids(:gravatar_upload_id)).where.not(id: profile_ids).pluck(:user_id, :created_at)
      posts = Post.unscoped.where(user_id: uploads.map(&:first).uniq, created_at: from..now).pluck(:user_id, :created_at)
      count(uploads, posts)
    end

    # Both lists are [user id, time] pairs. A member counts as lost when none of
    # the uploads led to a post.
    def count(uploads, posts)
      posted = posts.group_by(&:first)
      members = uploads.group_by(&:first)
      lost = members.count do |user_id, sent|
        times = posted.fetch(user_id, []).map(&:last)
        sent.none? { |_, at| times.any? { |time| time >= at && time <= at + POST_SECONDS } }
      end
      { uploaded: members.size, lost: lost }
    end

    def alarm?(drops)
      drops[:lost] >= MIN_PEOPLE && drops[:lost] * 100 > drops[:uploaded] * MAX_PERCENT
    end

    # The picture a sign-in with Google brings along is an upload as well.
    def profile_ids
      UploadReference.where(target_type: PROFILE).select(:upload_id)
    end

    def avatar_ids(column)
      UserAvatar.where.not(column => nil).select(column)
    end
  end
end
