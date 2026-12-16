# frozen_string_literal: true

class IndexSorumatikStudyEventsOnTypeAndTime < ActiveRecord::Migration[7.0]
  disable_ddl_transaction!

  def up
    # A concurrent build that was interrupted leaves an invalid index behind.
    remove_index :sorumatik_study_events, name: 'idx_sorumatik_study_events_type_time', if_exists: true
    add_index :sorumatik_study_events, %i[event_type occurred_at],
              name: 'idx_sorumatik_study_events_type_time', algorithm: :concurrently
  end

  def down
    remove_index :sorumatik_study_events, name: 'idx_sorumatik_study_events_type_time', if_exists: true
  end
end
