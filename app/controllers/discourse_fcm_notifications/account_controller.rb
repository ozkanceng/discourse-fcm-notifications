# frozen_string_literal: true

module DiscourseFcmNotifications
  # GET  /sorumatik/account         what the app's deletion screen needs to show
  # POST /sorumatik/account/delete  username (confirmation), delete_topics
  class AccountController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    before_action :ensure_logged_in
    skip_before_action :preload_json

    def show
      render json: AccountDeletion.info(current_user)
    end

    def destroy
      RateLimiter.new(current_user, 'sorumatik_account_delete', 5, 1.hour).performed!
      unless params[:username].to_s.strip.casecmp?(current_user.username)
        return render json: { error: 'username_mismatch' }, status: 422
      end

      delete_topics = ActiveModel::Type::Boolean.new.cast(params[:delete_topics]) == true
      render json: AccountDeletion.delete!(current_user, delete_topics: delete_topics)
    rescue AccountDeletion::StaffAccount
      render json: { error: 'staff_account' }, status: 403
    rescue AccountDeletion::ApiUnavailable
      render json: { error: 'try_again', retryable: true }, status: 503
    end
  end
end
