# frozen_string_literal: true

module DiscourseFcmNotifications
  # "This step is wrong": one report per student, video and step. Two students
  # on the same step of a stored video hide it and tell the admins.
  class StepReport < ActiveRecord::Base
    self.table_name = 'sorumatik_step_reports'

    HIDE_AT = 2
    REASONS = {
      'wrong_math' => 'işlem yanlış', 'wrong_drawing' => 'çizim yanlış',
      'voice_mismatch' => 'ses uymuyor', 'other' => 'başka'
    }.freeze

    # :reported, :hidden, or :ignored for a step the video does not have.
    def self.add!(user_id:, solution:, step_index:, reason:)
      result = :ignored
      solution.with_lock do
        if solution.served? && step_index.between?(0, solution.step_count - 1)
          report = find_or_initialize_by(user_id: user_id, topic_id: solution.topic_id, step_index: step_index,
                                         source_fingerprint: solution.source_fingerprint.to_s)
          # A report of the hidden video before this one counts for this one now.
          report.update!(solution_id: solution.id, reason: REASONS.key?(reason) ? reason : 'other')
          result = where(solution_id: solution.id, step_index: step_index).count >= HIDE_AT ? :hidden : :reported
          solution.hide! if result == :hidden
        end
      end
      result
    end

    # What the rake task prints.
    def self.table
      rows = group(:topic_id, :step_index, :reason).order(Arel.sql('COUNT(*) DESC'), topic_id: :desc).limit(200).count
      return 'Bildirim yok' if rows.empty?
      lines = rows.map { |(topic_id, step, reason), count| [topic_id, step + 1, REASONS.fetch(reason, reason), count] }
      ([%w[Konu Adım Neden Sayı]] + lines).map { |cells| cells.map { |cell| cell.to_s.ljust(16) }.join.rstrip }.join("\n")
    end
  end
end
