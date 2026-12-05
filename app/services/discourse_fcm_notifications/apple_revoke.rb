# frozen_string_literal: true

require 'net/http'
require 'json'
require 'openssl'
require 'base64'

module DiscourseFcmNotifications
  # Revokes the Sign in with Apple tokens of a user before the account is
  # deleted (App Store Review Guideline 5.1.1(v)). Apple sign-in comes from the
  # forum's Apple login plugin; its settings and the stored token are used when
  # present. Anything missing is logged and the deletion goes on.
  module AppleRevoke
    ENDPOINT = URI('https://appleid.apple.com/auth/revoke')
    AUDIENCE = 'https://appleid.apple.com'
    PROVIDER = 'apple'
    SETTING_NAMES = {
      client_id: %w[apple_client_id],
      team_id: %w[apple_team_id],
      key_id: %w[apple_key_id],
      pem: %w[apple_pem apple_private_key],
    }.freeze

    module_function

    # :revoked, :not_linked, :no_token, :not_configured or :failed.
    def revoke(user, site_setting: SiteSetting, transport: nil, now: Time.now.to_i)
      account = UserAssociatedAccount.find_by(user_id: user.id, provider_name: PROVIDER)
      return :not_linked if account.nil?

      token, hint = token_of(account)
      return log(:no_token, user) if token.nil?

      config = config(site_setting)
      return log(:not_configured, user) if config.nil?

      form = {
        client_id: config[:client_id],
        client_secret: client_secret(config, now: now),
        token: token,
        token_type_hint: hint,
      }
      code = (transport || method(:post_form)).call(form)
      code.to_i == 200 ? :revoked : log(:failed, user, "status=#{code}")
    rescue StandardError => e
      log(:failed, user, e.class.name)
    end

    def token_of(account)
      credentials = account.credentials.is_a?(Hash) ? account.credentials : {}
      refresh = credentials['refresh_token'].presence
      return [refresh, 'refresh_token'] if refresh
      access = credentials['token'].presence || credentials['access_token'].presence
      access ? [access, 'access_token'] : nil
    end

    def config(site_setting)
      values = SETTING_NAMES.transform_values do |names|
        name = names.find { |n| site_setting.respond_to?(n) && site_setting.public_send(n).to_s.strip != '' }
        name && site_setting.public_send(name).to_s.strip
      end
      values.values.all?(&:present?) ? values : nil
    end

    # ES256 JWT that Apple accepts as the client secret.
    def client_secret(config, now: Time.now.to_i)
      header = { alg: 'ES256', kid: config[:key_id] }
      claims = { iss: config[:team_id], iat: now, exp: now + 300, aud: AUDIENCE, sub: config[:client_id] }
      input = "#{b64(JSON.generate(header))}.#{b64(JSON.generate(claims))}"
      key = OpenSSL::PKey::EC.new(config[:pem].gsub('\n', "\n"))
      der = key.sign(OpenSSL::Digest.new('SHA256'), input)
      r, s = OpenSSL::ASN1.decode(der).value.map { |n| n.value.to_s(2).rjust(32, "\x00".b)[-32..] }
      "#{input}.#{b64(r + s)}"
    end

    def b64(data)
      Base64.urlsafe_encode64(data, padding: false)
    end

    def post_form(form)
      Net::HTTP.post_form(ENDPOINT, form).code
    end

    def log(result, user, detail = nil)
      Rails.logger.warn("sorumatik_account apple_revoke=#{result} user=#{user.id} #{detail}".strip)
      result
    end
  end
end
