# frozen_string_literal: true

module ::Jobs
  # "Delete my questions too" from the app's account deletion: soft-deletes
  # every public topic the user started, with its replies.
  class SorumatikDeleteUserTopics < ::Jobs::Base
    def execute(args)
      topic_ids = Array(args[:topic_ids]).map(&:to_i)
      return if topic_ids.empty?

      actor = Discourse.system_user
      Topic.where(id: topic_ids, user_id: args[:user_id].to_i).find_each do |topic|
        post = topic.first_post
        next if post.nil?
        PostDestroyer.new(actor, post, context: DiscourseFcmNotifications::AccountDeletion::CONTEXT).destroy
      end
    end
  end
end
