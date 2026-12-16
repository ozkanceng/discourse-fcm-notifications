module DiscourseFcmNotifications
  class StudyFeaturesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    before_action :ensure_logged_in
    skip_before_action :preload_json

    def question_matches
      normalized = normalize_text(params[:normalized_text])
      hash = params[:image_hash].to_s.strip
      category_id = params[:category_id].to_i
      return render json: { matches: [] } if category_id <= 0

      matches = Topic.visible
        .where(category_id: category_id)
        .where('user_id != ?', current_user.id)
        .order(created_at: :desc)
        .limit(50)
      matches = matches.filter_map do |topic|
        raw = topic.try(:first_post).try(:raw).to_s
        normalized_raw = normalize_text(raw)
        hash_match = hash.present? && topic.custom_fields.to_h['sorumatik_image_hash'] == hash
        text_match = normalized.present? && normalized_raw.include?(normalized)
        next unless hash_match || text_match

        {
          topic_id: topic.id,
          title: topic.title,
          thumbnail_url: nil,
          confidence: hash_match ? 1.0 : 0.8,
          has_solution: topic.posts_count.to_i > 1
        }
      end.first(3)
      render json: { matches: matches }
    end

    def study_events
      # The app sends again what was not accepted, so a refused burst loses nothing.
      RateLimiter.new(current_user, 'sorumatik-study-events', 60, 1.minute).performed!
      incoming = params[:events].is_a?(Array) ? params[:events] : []
      rows = incoming.first(200).filter_map do |event|
        row = StudyEventIntake.normalize(event.respond_to?(:to_unsafe_h) ? event.to_unsafe_h.to_h : event)
        row&.merge(user_id: current_user.id)
      end
      accepted = rows.empty? ? 0 : SorumatikStudyEvent.insert_all(rows, unique_by: %i[user_id event_id]).length
      render json: { accepted: accepted }
    end

    def attach_image_hash
      topic = Topic.find(params[:topic_id])
      raise Discourse::NotFound unless topic.user_id == current_user.id
      image_hash = params[:image_hash].to_s.strip
      return render json: { error: 'invalid_hash' }, status: :unprocessable_entity if image_hash.blank? || image_hash.length > 128

      topic.custom_fields['sorumatik_image_hash'] = image_hash
      topic.save_custom_fields
      render json: { saved: true }
    end

    private

    def normalize_text(value)
      value.to_s.downcase.gsub(/[^\p{L}\p{N}]+/, ' ').squeeze(' ').strip
    end
  end
end
