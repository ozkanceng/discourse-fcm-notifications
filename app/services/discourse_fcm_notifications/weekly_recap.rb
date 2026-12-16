# frozen_string_literal: true

require 'date'

module DiscourseFcmNotifications
  # A student's week (Monday to Sunday, Istanbul) for the Sunday push and the
  # summary card of the app. On Sunday it is the week that ends that day, on
  # other days the last finished one, so the push can also be opened later.
  module WeeklyRecap
    MIN_ACTIVITIES = 3
    STREAK_DAYS = 60
    MAX_EVENTS = 5_000
    TOPICS = 5
    TYPES = (StudyEventIntake::STUDY_TYPES + ['video_finished']).freeze

    module_function

    def for_user(user, now: Time.now)
      today = istanbul_date(now)
      start = week_start(today)
      from = now - STREAK_DAYS * 86_400
      events = SorumatikStudyEvent.where(user_id: user.id, event_type: TYPES).where('occurred_at >= ?', from)
                                  .order(occurred_at: :desc).limit(MAX_EVENTS).pluck(:event_type, :occurred_at, :payload)
      build(start: start, today: today, events: events, questions: question_times(user, from), lessons: SharedLessons.list)
    end

    # Pure: [events] are [type, time, payload], [questions] times.
    def build(start:, today:, events:, questions:, lessons: [])
      week = start..(start + 6)
      dated = events.map { |type, at, payload| [event_date(type, at), type, payload.is_a?(Hash) ? payload : {}] }
      asked = questions.map { |at| istanbul_date(at) }
      days = (dated.map(&:first) + asked).uniq

      topics = Hash.new(0)
      mistakes = Hash.new(0)
      correct = wrong = 0
      done = dated.select { |date, _, _| week.cover?(date) }
      done.each do |_, type, payload|
        right, bad = answers(type, payload)
        correct += right
        wrong += bad
        area = payload['focus_area'].to_s.gsub(/\s+/, ' ').strip[0, 60]
        next if area.empty?
        topics[area] += [right + bad, 1].max
        mistakes[area] += bad if bad.positive?
      end

      questions_asked = asked.count { |date| week.cover?(date) }
      names = ranked(topics)
      hardest = ranked(mistakes).first
      lesson = suggested_lesson(lessons, [hardest, *names].compact, start)
      {
        week_start: start.strftime('%Y-%m-%d'),
        # A question is also sent as a topicCreated event.
        activities: questions_asked + done.count { |_, type, _| type != 'topicCreated' },
        questions: questions_asked,
        videos: done.count { |_, type, _| type == 'video_finished' },
        correct: correct,
        wrong: wrong,
        streak_days: streak(days, [today, week.last].min),
        topics: names.first(TOPICS).map do |name|
          { name: name, count: topics[name], subject: lesson_named(lessons, name)&.fetch('subject', nil) }
        end,
        hardest: hardest,
        suggested_lesson_key: lesson&.fetch('key', nil),
        suggested_lesson_title: lesson&.fetch('title', nil),
      }
    end

    def istanbul_date(time)
      (time.getutc + IstanbulDay::OFFSET).to_date
    end

    # Monday of the newest week that is over or ends today.
    def week_start(today)
      day = today - 6
      day - (day.cwday - 1)
    end

    # The app writes study events in the phone's own time without a zone, funnel
    # events in UTC.
    def event_date(type, at)
      type == 'video_finished' ? istanbul_date(at) : at.getutc.to_date
    end

    # [right, wrong] of a quiz answer or an exam.
    def answers(type, payload)
      data = payload['metadata'].is_a?(Hash) ? payload['metadata'] : {}
      case type
      when 'aiQuizAnswer'
        count = payload['count'].to_i.clamp(1, 100)
        return [count, 0] if data['was_correct'].to_s == 'true'
        data['was_correct'].to_s == 'false' ? [0, count] : [0, 0]
      when 'aiExamQuestion'
        [data['correct'].to_i.clamp(0, 500), data['mistakes'].to_i.clamp(0, 500)]
      else
        [0, 0]
      end
    end

    # Names by count; equal counts by name, so the order never jumps.
    def ranked(counts)
      counts.sort_by { |name, count| [-count, name] }.map(&:first)
    end

    # Study days in a row up to [last]; a day not studied yet does not break it.
    def streak(days, last)
      last -= 1 unless days.include?(last)
      count = 0
      count += 1 while days.include?(last - count)
      count
    end

    def lesson_named(lessons, name)
      lessons.find { |lesson| fold(lesson['title']) == fold(name) }
    end

    # The lesson of the hardest topic, or else of one studied most: by its title,
    # or one of its subject, another one each week.
    def suggested_lesson(lessons, names, start)
      names.each do |name|
        lesson = lesson_named(lessons, name)
        return lesson if lesson
        same_subject = lessons.select { |item| fold(item['subject']) == fold(name) }
        return same_subject[start.cweek % same_subject.size] if same_subject.any?
      end
      nil
    end

    def fold(text)
      text.to_s.downcase(:turkic).gsub(/\s+/, ' ').strip
    end

    # Open and private questions; a topic that only holds a video lesson is none.
    def question_times(user, from)
      mine = Topic.where(user_id: user.id).where('topics.created_at >= ?', from)
      lessons = TopicTag.where(tag_id: Tag.where(name: BlackboardJobsController::LESSON_TAG).select(:id)).select(:topic_id)
      open = mine.where(archetype: Archetype.default).where.not(id: lessons)
      closed = mine.where(archetype: Archetype.private_message)
                   .where(id: TopicCustomField.where(name: 'sorumatik_private_question', value: 'true').select(:topic_id))
      open.pluck(:created_at) + closed.pluck(:created_at)
    end
  end
end
