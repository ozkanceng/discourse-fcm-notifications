# frozen_string_literal: true

module DiscourseFcmNotifications
  # Account deletion requested from the Sorumatik app (store requirement).
  #
  # Order: the API (api.sorumatik.co) deletes its Sorumatik data first, so a
  # failure there leaves the forum account untouched and the app can retry.
  # Then the Apple tokens are revoked, the plugin's own rows go, sessions end
  # and the forum user is anonymized (it has posts) or destroyed (it has none).
  # Public posts stay anonymized; with delete_topics the user's own topics are
  # deleted by a job right after.
  module AccountDeletion
    class StaffAccount < StandardError; end
    class ApiUnavailable < StandardError; end

    CONTEXT = 'sorumatik_app_account_deletion'

    module_function

    def info(user)
      {
        username: user.username,
        can_delete: !user.staff?,
        other_apps: other_apps(user),
        apple_linked: UserAssociatedAccount.exists?(user_id: user.id, provider_name: AppleRevoke::PROVIDER),
        topic_count: own_topics(user.id).count,
      }
    end

    # Public topics the user started; private messages are not included.
    def own_topics(user_id)
      Topic.where(user_id: user_id, archetype: Archetype.default)
    end

    # true / false from the API; nil when it cannot tell (not configured or down).
    def other_apps(user)
      return nil unless SorumatikApi.configured?
      SorumatikApi.request(:get, "/internal/v1/sorumatik/accounts/#{user.id.to_i}")['other_apps'] == true
    rescue StandardError => e
      Rails.logger.warn("sorumatik_account info_failed user=#{user.id} error=#{e.class}")
      nil
    end

    def delete!(user, delete_topics: false, actor: Discourse.system_user)
      raise StaffAccount if user.staff?

      delete_api_data!(user.id)
      apple = AppleRevoke.revoke(user)
      cleanup_plugin_data!(user.id)
      topic_ids = delete_topics ? own_topics(user.id).pluck(:id) : []
      end_sessions!(user)

      mode =
        if Post.with_deleted.where(user_id: user.id).exists?
          UserAnonymizer.new(user, actor, {}).make_anonymous
          'anonymized'
        else
          UserDestroyer.new(actor).destroy(user, delete_posts: false, context: CONTEXT, quiet: true)
          'destroyed'
        end

      Jobs.enqueue(:sorumatik_delete_user_topics, user_id: user.id, topic_ids: topic_ids) if topic_ids.any?
      Rails.logger.info("sorumatik_account deleted user=#{user.id} mode=#{mode} topics=#{topic_ids.size} apple=#{apple}")
      { status: 'deleted', mode: mode, topics_queued: topic_ids.size }
    end

    # Raises ApiUnavailable so nothing is deleted on the forum while the API keeps data.
    def delete_api_data!(user_id)
      return :not_configured unless SorumatikApi.configured?
      SorumatikApi.request(:post, "/internal/v1/sorumatik/accounts/#{user_id.to_i}/delete", timeout: 15)
    rescue StandardError => e
      Rails.logger.error("sorumatik_account api_delete_failed user=#{user_id} error=#{e.class}")
      raise ApiUnavailable
    end

    # Rows of this plugin that point at the user. Safe to repeat.
    def cleanup_plugin_data!(user_id)
      DeviceToken.where(user_id: user_id).delete_all
      SorumatikStudyEvent.where(user_id: user_id).delete_all
      StudyRoomEvent.where(actor_id: user_id).delete_all
      StudyRoomMember.where(user_id: user_id).delete_all
      StudyRoom.where(owner_id: user_id).find_each do |room|
        StudyRoomEvent.where(room_id: room.id).delete_all
        StudyRoomMember.where(room_id: room.id).delete_all
        room.delete
      end
      BlackboardSolution.where(generated_by_id: user_id).update_all(generated_by_id: nil)
      UserCustomField.where(user_id: user_id, name: PLUGIN_NAME).delete_all
    end

    def end_sessions!(user)
      UserApiKey.where(user_id: user.id).destroy_all
      UserAuthToken.where(user_id: user.id).destroy_all
    end
  end
end
