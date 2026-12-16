# frozen_string_literal: true

desc 'Sorumatik: retention, answers and AI cost of the last days next to the plan targets (read-only)'
task 'sorumatik:weekly_report', [:days] => :environment do |_, args|
  report = DiscourseFcmNotifications::WeeklyReport
  puts report.render(report.new(days: args[:days] || 7).data)
end
