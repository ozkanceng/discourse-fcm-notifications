# frozen_string_literal: true

module DiscourseFcmNotifications
  # Members whose name has a letter outside ASCII could not send a question
  # until 3.3.35. Each of them who never got a question through is told once,
  # by hand: rake sorumatik:unicode_apology:send. Nothing here starts by itself.
  module UnicodeApology
    SINCE = Time.utc(2026, 10, 28, 21).freeze # 29 October 00:00 in Istanbul
    FIXED_BUILD = 294 # 3.3.35
    TOLD_FIELD = 'sorumatik_unicode_apology'
    FIRST_HOUR = 10
    LAST_HOUR = 20

    module_function

    def members
      User.where('users.id > 0').where(active: true, staged: false).where('users.created_at >= ?', SINCE)
          .where('users.suspended_till IS NULL OR users.suspended_till < ?', Time.now)
          .where('octet_length(users.username) <> char_length(users.username)')
          .where('NOT EXISTS (SELECT 1 FROM topics WHERE topics.user_id = users.id)')
    end

    def waiting
      members.where.not(id: told_ids).where(id: DeviceToken.select(:user_id))
    end

    def told_ids
      UserCustomField.where(name: TOLD_FIELD).select(:user_id)
    end

    # Queues one push per member, evenly over the daytime. Safe to run again.
    def start!(now = Time.now)
      ids = waiting.order(:id).pluck(:id)
      ids.zip(delays(ids.size, now)).each { |id, delay| Jobs.enqueue_in(delay, :unicode_apology_push, user_id: id) }
      ids.size
    end

    # Marks the member as told before the push, so nobody can be told twice.
    def claim(user_id)
      user = waiting.find_by(id: user_id)
      return if user.nil? || Pusher.push_disabled_by_user?(user)
      user.with_lock do
        next if UserCustomField.exists?(user_id: user.id, name: TOLD_FIELD)
        UserCustomField.create!(user_id: user.id, name: TOLD_FIELD, value: Time.now.utc.iso8601)
        user
      end
    end

    def unclaim(user_id)
      UserCustomField.where(user_id: user_id, name: TOLD_FIELD).delete_all
    end

    # Build and platform of the phone seen last; the build is nil before 3.3.35.
    def device(user_id)
      build, platform = DeviceToken.where(user_id: user_id).order(last_seen_at: :desc).pick(:app_build, :platform)
      { fixed: build.to_i >= FIXED_BUILD, platform: platform }
    end

    # Seconds from [now] for each of [count] pushes: over the rest of today, or
    # over the next whole day when less than an hour is left.
    def delays(count, now = Time.now)
      first = wait(now)
      left = LAST_HOUR * 3600 - second_of_day(now + first)
      if left < 3600
        first += left + (24 - LAST_HOUR + FIRST_HOUR) * 3600
        left = (LAST_HOUR - FIRST_HOUR) * 3600
      end
      Array.new(count) { |index| first + index * left / count }
    end

    # Seconds until a push may go out; 0 between 10:00 and 20:00 in Istanbul.
    def wait(now = Time.now)
      second = second_of_day(now)
      return FIRST_HOUR * 3600 - second if second < FIRST_HOUR * 3600
      second < LAST_HOUR * 3600 ? 0 : (24 + FIRST_HOUR) * 3600 - second
    end

    def second_of_day(time)
      local = time.getutc + IstanbulDay::OFFSET
      local.hour * 3600 + local.min * 60 + local.sec
    end

    # Totals only, for the rake task.
    def preview
      ids = waiting.pluck(:id)
      fixed = ids.count { |id| device(id)[:fixed] }
      [
        "Adı yüzünden soru gönderemeyen, konusu olmayan üye: #{members.count}",
        "Daha önce bildirim alan: #{members.where(id: told_ids).count}",
        "Bildirim gidecek (telefonu kayıtlı): #{ids.size}",
        "  3.3.35 ve üstü, \"ilk sorun bizden\": #{fixed}",
        "  eski ya da bilinmeyen sürüm, \"uygulamayı güncelle\": #{ids.size - fixed}",
      ].join("\n")
    end
  end
end
