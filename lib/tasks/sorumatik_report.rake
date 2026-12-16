# frozen_string_literal: true

# Both Discourse and the plugin's engine load this file.
unless Rake::Task.task_defined?('sorumatik:weekly_report')
  desc 'Sorumatik: retention, answers and AI cost of the last days next to the plan targets (read-only)'
  task 'sorumatik:weekly_report', [:days] => :environment do |_, args|
    report = DiscourseFcmNotifications::WeeklyReport
    puts report.render(report.new(days: args[:days] || 7).data)
  end

  desc 'Sorumatik: members of the last 24 hours who uploaded a photo but sent no question (read-only)'
  task 'sorumatik:photo_drops' => :environment do
    drops = DiscourseFcmNotifications::PhotoDrops.last_day
    puts "Fotoğraf yükleyen #{drops[:uploaded]} üyenin #{drops[:lost]} tanesi 10 dakikada soru göndermedi" \
         "#{' (uyarı sınırı aşıldı)' if DiscourseFcmNotifications::PhotoDrops.alarm?(drops)}"
  end

  desc 'Sorumatik: video steps students reported as wrong, most reported first (read-only)'
  task 'sorumatik:step_reports' => :environment do
    puts DiscourseFcmNotifications::StepReport.table
  end

  desc 'Sorumatik: how many members the one-time apology for non-ASCII names reaches (read-only)'
  task 'sorumatik:unicode_apology:preview' => :environment do
    puts DiscourseFcmNotifications::UnicodeApology.preview
  end

  desc 'Sorumatik: queue the one-time apology. Refill the energy on the API first. Needs CONFIRM=1'
  task 'sorumatik:unicode_apology:send' => :environment do
    puts DiscourseFcmNotifications::UnicodeApology.preview
    abort 'Gönderilmedi. Önce API enerjiyi doldurmalı; sonra CONFIRM=1 ile çalıştır.' unless ENV['CONFIRM'] == '1'
    puts "Sıraya alındı: #{DiscourseFcmNotifications::UnicodeApology.start!}"
  end
end
