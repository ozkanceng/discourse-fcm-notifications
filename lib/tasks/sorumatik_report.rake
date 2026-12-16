# frozen_string_literal: true

# Both Discourse and the plugin's engine load this file.
unless Rake::Task.task_defined?('sorumatik:weekly_report')
  desc 'Sorumatik: retention, answers and AI cost of the last days next to the plan targets (read-only)'
  task 'sorumatik:weekly_report', [:days] => :environment do |_, args|
    report = DiscourseFcmNotifications::WeeklyReport
    puts report.render(report.new(days: args[:days] || 7).data)
  end
end
