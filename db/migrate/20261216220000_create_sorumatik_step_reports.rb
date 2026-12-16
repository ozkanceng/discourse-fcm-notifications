# frozen_string_literal: true

class CreateSorumatikStepReports < ActiveRecord::Migration[7.0]
  def change
    create_table :sorumatik_step_reports do |t|
      t.integer :user_id, null: false
      t.integer :topic_id, null: false
      t.bigint :solution_id, null: false
      t.string :source_fingerprint, null: false, default: ''
      t.integer :step_index, null: false
      t.string :reason, null: false
      t.timestamps
    end

    add_index :sorumatik_step_reports, %i[user_id topic_id source_fingerprint step_index],
              unique: true, name: 'idx_sorumatik_step_reports_once'
    add_index :sorumatik_step_reports, %i[solution_id step_index]
    add_index :sorumatik_step_reports, :topic_id
    add_foreign_key :sorumatik_step_reports, :users, column: :user_id, on_delete: :cascade
    add_foreign_key :sorumatik_step_reports, :topics, column: :topic_id, on_delete: :cascade
  end
end
