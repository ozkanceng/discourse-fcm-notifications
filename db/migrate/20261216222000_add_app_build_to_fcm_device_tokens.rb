# frozen_string_literal: true

class AddAppBuildToFcmDeviceTokens < ActiveRecord::Migration[7.0]
  def change
    add_column :fcm_device_tokens, :app_build, :integer
  end
end
