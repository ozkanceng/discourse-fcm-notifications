# frozen_string_literal: true

class CreateSorumatikShareLinks < ActiveRecord::Migration[7.0]
  def change
    create_table :sorumatik_share_links do |t|
      t.string :code, null: false, limit: 20
      t.integer :user_id, null: false
      t.integer :topic_id
      t.string :lesson_key, limit: 80
      t.string :title, limit: 300
      t.binary :image
      t.string :image_type, limit: 20
      t.timestamps
    end

    add_index :sorumatik_share_links, :code, unique: true
    add_index :sorumatik_share_links, %i[user_id topic_id], unique: true, where: 'topic_id IS NOT NULL'
    add_index :sorumatik_share_links, %i[user_id lesson_key], unique: true, where: 'lesson_key IS NOT NULL'
    add_index :sorumatik_share_links, :topic_id
    add_foreign_key :sorumatik_share_links, :users, column: :user_id, on_delete: :cascade
    add_foreign_key :sorumatik_share_links, :topics, column: :topic_id, on_delete: :cascade
  end
end
