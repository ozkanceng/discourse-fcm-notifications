# frozen_string_literal: true

module DiscourseFcmNotifications
  # Share links of video solutions and lessons:
  #   POST /sorumatik/share-links   a signed-in student gets the link
  #   GET  /v/:code                 public page with the first two steps
  #   GET  /v/:code.json            what the app opens
  #   GET  /v/:code/image           the board picture, or the Sorumatik cover
  # What the link points to is checked as a visitor on every request, so a
  # deleted or hidden question takes its page and picture down.
  class ShareLinksController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    skip_before_action :preload_json
    skip_before_action :check_xhr, :redirect_to_login_if_required, :redirect_to_profile_if_required,
                       only: %i[show image], raise: false
    before_action :ensure_logged_in, only: :create

    COVER = File.expand_path('../../../public/images/share_cover.png', __dir__)
    POLICY = "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"

    def create
      RateLimiter.new(current_user, 'sorumatik_share_link_min', 10, 1.minute).performed!
      RateLimiter.new(current_user, 'sorumatik_share_link_day', 60, 1.day).performed!

      picture = {}
      if params[:image].present?
        picture = read_image(params[:image])
        return render json: { error: 'invalid_image' }, status: :unprocessable_entity unless picture
      end

      link = params[:lesson_key].present? ? share_lesson(picture) : share_topic(picture)
      render json: { url: link.url } if link
    end

    def show
      link = ShareLink.without_image.find_by(code: params[:code])
      content = link && content_of(link)
      response.headers['X-Robots-Tag'] = 'noindex'
      return show_json(link, content) if params[:format] == 'json'

      response.headers['Content-Security-Policy'] = POLICY
      return render html: SharePage.not_found.html_safe, layout: false, status: :not_found unless content
      expires_in 10.minutes, public: true
      page = SharePage.render(**content, code: link.code, url: link.url, image_url: link.image_url)
      render html: page.html_safe, layout: false
    end

    def image
      link = ShareLink.find_by(code: params[:code])
      return head :not_found unless link && content_of(link)
      expires_in 10.minutes, public: true
      response.headers['X-Robots-Tag'] = 'noindex'
      response.headers['X-Content-Type-Options'] = 'nosniff'
      # Not send_file: nginx only serves files below Discourse's own public folder.
      send_data link.image_type ? link.image : File.binread(COVER), type: link.image_type || 'image/png', disposition: 'inline'
    end

    private

    def share_topic(picture)
      topic = public_topic(params[:topic_id])
      return render_error('not_shareable', :forbidden) unless topic
      ShareLink.share!(user_id: current_user.id, topic_id: topic.id, **picture)
    end

    # The title comes from the API, so nobody can write their own text on our page.
    def share_lesson(picture)
      key = params[:lesson_key].to_s
      lesson = SharedLessons.find(key)
      return render_error('lesson_not_found', :not_found) unless lesson
      ShareLink.share!(user_id: current_user.id, lesson_key: key, title: lesson['title'][0, 300], **picture)
    rescue SorumatikApi::RequestError, SystemCallError, SocketError, IOError, Timeout::Error, JSON::ParserError => e
      Rails.logger.warn("share link lesson unavailable: #{e.class}")
      render_error('unavailable', :service_unavailable)
    end

    def render_error(code, status)
      render json: { error: code }, status: status
      nil
    end

    def show_json(link, content)
      return render json: { error: 'not_found' }, status: :not_found unless content
      target = link.topic_id ? { topic_id: link.topic_id } : { lesson_key: link.lesson_key }
      render json: target.merge(title: content[:title])
    end

    # { title:, steps: }, or nil when a visitor may not see it (any more).
    def content_of(link)
      if link.topic_id
        topic = public_topic(link.topic_id)
        return topic && { title: topic.title, steps: topic_steps(topic) }
      end
      lesson = SharedLessons.find(link.lesson_key)
      lesson && { title: lesson['title'], steps: lesson['steps'] }
    rescue StandardError => e
      # The page without steps is better than none while the API is away.
      raise if link.topic_id
      Rails.logger.warn("share page without its lesson: #{e.class}")
      { title: link.title, steps: [] }
    end

    def public_topic(id)
      topic = Topic.find_by(id: id)
      topic if topic&.visible? && !topic.private_message? && Guardian.new(nil).can_see?(topic)
    end

    def topic_steps(topic)
      solutions = BlackboardSolution.where(topic_id: topic.id, status: ['ready', BlackboardSolution::RAW])
      solution = solutions.order(Arel.sql("language = 'tr' DESC, status = 'ready' DESC, created_at DESC")).first
      solution ? SolutionSteps.texts(solution.solution_json, language: solution.language) : []
    end

    def read_image(file)
      return nil unless file.respond_to?(:read) && file.size <= ShareImage::MAX_BYTES
      bytes = file.read
      type = ShareImage.type(bytes)
      type && { image: bytes, image_type: type }
    end
  end
end
