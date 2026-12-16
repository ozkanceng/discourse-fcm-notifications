# frozen_string_literal: true

require 'json'
require 'zlib'
require 'time'

module DiscourseFcmNotifications
  # The numbers of the retention plan (sorumatik_app docs/plans/elde-tutma, §1)
  # for the last days, next to the start values and the targets. Read-only.
  #   rake "sorumatik:weekly_report[7]"
  class WeeklyReport
    # [start, target] as measured on 2026-12-16; `lost` is 11 people in 8 days (11/783).
    PLAN = {
      asked: ['%49', '%70–75'], first_week: ['%28', '%40'], next_day: ['%20', '%30'],
      unanswered: ['%3,8', '%1 altı'], lost: ['%1,4', '%1 altı'], payments: ['6/34', '10/34 düzeyi'],
    }.freeze
    FIRST_WEEK_DAYS = 8
    RETRY_SECONDS = 600
    LOGS = '/var/log/nginx/access.log*'
    LOG_LINE = %r{\A\[([^\]]+)\] "[^"]*" (\S+) "POST /posts\.json[^"]*" "([^"]*)" "[^"]*" (\d+) }

    def initialize(days: 7, now: Time.now)
      @days = days.to_i.clamp(1, 90)
      @now = now
      @since = now - @days * 86_400
    end

    def data
      { days: @days, since: @since, now: @now, new_members: new_members, cohort: cohort, answers: answers,
        sends: sends, videos: videos, events: events, api: api }
    end

    def self.render(data)
      cohort, answers, sends, videos = data.values_at(:cohort, :answers, :sends, :videos)
      api = data[:api]
      lines = ["Sorumatik raporu: #{day(data[:since])} – #{day(data[:now])} (#{data[:days]} gün)", '',
               row('Ölçüt', 'Bu dönem', 'Başlangıç', 'Hedef')]
      lines << row('Yeni üye (uygulama)', data[:new_members])
      lines << row('Soru soran yeni üye*', share(cohort[:asked], cohort[:size]), *PLAN[:asked])
      lines << row('İlk hafta geri gelen*', share(cohort[:first_week], cohort[:size]), *PLAN[:first_week])
      lines << row('Ertesi gün gelen*', share(cohort[:next_day], cohort[:size]), *PLAN[:next_day])
      lines << row('Cevapsız kalan soru', share(answers[:failed], answers[:total], 1), *PLAN[:unanswered])
      lines << row('Reddedilip kaybolan soru', sends ? share(sends[:lost], sends[:accepted], 1) : 'ölçülemedi', *PLAN[:lost])
      payments = api && api['payments']
      lines << row('Ödemesini düzelten (Play)', payments ? "#{payments['recovered']}/#{payments['failed']}" : 'ölçülemedi', *PLAN[:payments])
      budget = api && api['budget']
      lines << row('Yeni özelliklerin gideri', budget ? "₺#{number(budget['spent'])} (#{budget['month']})" : 'ölçülemedi',
                   '–', budget ? "₺#{number(budget['limit'])} altı" : '')
      lines << row('Play puanı', 'Play Console', '2,67', '4,0 üstü')
      lines << '' << "* #{data[:days] + FIRST_WEEK_DAYS}–#{FIRST_WEEK_DAYS} gün önce üye olan #{cohort[:size]} kişi."
      lines << '' << "Video: #{videos[:count]} video, #{videos[:users]} kişi"
      lines << 'Uygulama olayları (3.3.35 ile gelir):'
      lines << '  henüz yok' if data[:events].empty?
      data[:events].each { |type, (count, users)| lines << "  #{type}: #{count} kez, #{users} kişi" }
      lines << ''
      if api
        lines << "Yapay zekâ gideri: ₺#{number(api['cost']['try'])}"
        api['cost']['features'].sort_by { |_, value| -value['try'] }.each do |name, value|
          lines << "  #{name}: ₺#{number(value['try'])} (#{value['count']} işlem)"
        end
      else
        lines << 'Yapay zekâ gideri: API cevap vermedi'
      end
      lines.join("\n")
    end

    def self.row(*cells)
      cells = cells.map(&:to_s)
      [cells[0].ljust(28), cells[1].to_s.ljust(22), cells[2].to_s.ljust(12), cells[3].to_s].join.rstrip
    end

    def self.share(part, whole, digits = 0)
      return 'veri yok' if whole.to_i.zero?
      percent = format("%.#{digits}f", part * 100.0 / whole).tr('.', ',')
      "%#{percent} (#{part}/#{whole})"
    end

    def self.number(value)
      value.to_f.round.to_s.reverse.scan(/\d{1,3}/).join('.').reverse
    end

    def self.day(time)
      (time.getutc + IstanbulDay::OFFSET).strftime('%d.%m.%Y')
    end

    # People whose send the server refused (422, 429) and who got no accepted
    # send on a later line within 10 minutes. The app often retries in the same
    # second, so the order of the lines counts, not the clock. Refusals of one
    # address less than 10 minutes apart are one lost question. [lines] are web
    # server log lines, oldest first.
    def self.lost_sends(lines, since:)
      sends = Hash.new { |hash, key| hash[key] = [] }
      lines.each do |line|
        next unless line.include?('POST /posts.json')
        match = LOG_LINE.match(line.scrub) or next
        next unless match[3].match?(/Dart|SorumatikApp/)
        at = Time.strptime(match[1], '%d/%b/%Y:%H:%M:%S %z')
        sends[match[2]] << [at.to_i, match[4].to_i] if at >= since
      end
      { lost: sends.values.sum { |list| lost_episodes(list) },
        accepted: sends.values.sum { |list| list.count { |_, status| status == 200 } } }
    end

    def self.lost_episodes(list)
      last_lost = nil
      list.each_with_index.count do |(at, status), index|
        next false unless [422, 429].include?(status)
        next false if list[(index + 1)..].any? { |later, result| result == 200 && later - at <= RETRY_SECONDS }
        new_episode = last_lost.nil? || at - last_lost > RETRY_SECONDS
        last_lost = at
        new_episode
      end
    end
    private_class_method :lost_episodes

    # Members who signed in from the app.
    def self.app_user_ids
      UserApiKeyClient.joins(:keys).where(application_name: 'Sorumatik').select('user_api_keys.user_id')
    end

    private

    def app_users
      User.where('users.id > 0').where(id: self.class.app_user_ids)
    end

    def new_members
      app_users.where(created_at: @since..@now).count
    end

    # Members whose whole first week is over.
    def cohort
      joined = app_users.where(created_at: (@since - FIRST_WEEK_DAYS * 86_400)..(@now - FIRST_WEEK_DAYS * 86_400))
                        .pluck(:id, :created_at).to_h
      ids = joined.keys
      active = Hash.new { |hash, key| hash[key] = {} }
      note = ->(rows) { rows.each { |id, at| active[id][(at.to_date - joined[id].to_date).to_i] = true } }
      note.call(UserVisit.where(user_id: ids).pluck(:user_id, :visited_at))
      note.call(SorumatikStudyEvent.where(user_id: ids).distinct.pluck(:user_id, Arel.sql('occurred_at::date')))
      note.call(Post.where(user_id: ids).pluck(:user_id, :created_at))
      asked = Topic.unscoped.where(user_id: ids, archetype: %w[regular private_message]).distinct.count(:user_id)
      { size: ids.size, asked: asked, next_day: active.values.count { |days| days[1] },
        first_week: active.values.count { |days| (1..7).any? { |day| days[day] } } }
    end

    # Out of energy is a limit, not a lost answer.
    def answers
      return { failed: 0, total: 0 } unless defined?(::SorumatikOcr::AiGeneration)
      all = ::SorumatikOcr::AiGeneration.where(created_at: @since..@now)
      { total: all.count,
        failed: all.where(state: 'failed').where("COALESCE(error->>'code', '') <> 'quota_exceeded'").count }
    end

    def videos
      made = BlackboardSolution.where(created_at: @since..@now)
      { count: made.count, users: made.distinct.count(:generated_by_id) }
    end

    def events
      found = SorumatikStudyEvent.where(event_type: StudyEventIntake::FUNNEL.keys, occurred_at: @since..@now)
                                 .group(:event_type).pluck(:event_type, Arel.sql('COUNT(*)'), Arel.sql('COUNT(DISTINCT user_id)'))
      found.to_h { |type, count, users| [type, [count, users]] }
    end

    # The web server keeps about 8 days.
    def sends
      files = Dir[LOGS].reject { |file| file.include?('letsencrypt') || File.mtime(file) < @since }
      return if files.empty?
      lines = files.sort_by { |file| File.mtime(file) }.lazy.flat_map do |file|
        (file.end_with?('.gz') ? Zlib::GzipReader : File).open(file) { |io| io.each_line.grep(%r{POST /posts\.json}n) }
      end
      self.class.lost_sends(lines, since: @since)
    rescue SystemCallError
      nil
    end

    def api
      SorumatikApi.request(:get, "/internal/v1/sorumatik/report?days=#{@days}", timeout: 60)
    rescue StandardError
      nil
    end
  end
end
