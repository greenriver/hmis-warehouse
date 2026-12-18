###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Devise (AUTH_METHOD=devise) authentication behavior for User / Hmis::User.
#
module DeviseUser
  extend ActiveSupport::Concern

  class_methods do
    # One-time cleanup for users whose 2FA is off but who still hold a secret or remembered devices
    # from before disable_2fa! cleared them. Users mid-setup (confirmed_2fa == 1) keep their secret.
    def revoke_stale_two_factor_state!
      two_factor_off = with_deleted.where(otp_required_for_login: false)
      cleared = {
        otp_secret: nil,
        encrypted_otp_secret: nil,
        encrypted_otp_secret_iv: nil,
        encrypted_otp_secret_salt: nil,
        otp_backup_codes: nil,
        confirmed_2fa: 0,
      }

      PaperTrail.request(whodunnit: system_user.id.to_s) do
        transaction do
          TwoFactorsMemorizedDevice.where(user_id: two_factor_off.select(:id)).delete_all
          two_factor_off.where.not(confirmed_2fa: 1).find_each do |user|
            next if cleared.all? { |column, value| user[column] == value }

            # paper_trail.update_columns records a version without running validations or callbacks.
            user.paper_trail.update_columns(cleared)
          end
        end
      end
    end

    def setup_system_user
      user = find_by(email: 'noreply@greenriver.com')
      return user if user.present?

      user = only_deleted.find_by(email: 'noreply@greenriver.com')
      user&.restore
      return user if user.present?

      invite!(email: 'noreply@greenriver.com', first_name: 'System', last_name: 'User', agency_id: 0) do |u|
        u.skip_invitation = true
      end
    end
  end

  included do
    # Doorkeeper is in the :devise Gemfile group, so Doorkeeper::AccessGrant is undefined under jwt.
    # dependent: :delete_all resolves that constant in a destroy callback, so declaring these in the
    # shared User concern would raise on every User destroy under jwt, not only when the association
    # is read.
    has_many :access_grants, class_name: 'Doorkeeper::AccessGrant', foreign_key: :resource_owner_id, dependent: :delete_all # or :destroy if you need callbacks
    has_many :access_tokens, class_name: 'Doorkeeper::AccessToken', foreign_key: :resource_owner_id, dependent: :delete_all # or :destroy if you need callbacks

    # Include default devise modules. Others available are:
    devise :invitable,
           :recoverable,
           :rememberable,
           :trackable,
           # :validatable,
           :secure_validatable,
           :lockable,
           :timeoutable,
           :confirmable,
           :session_limitable,
           :pwned_password,
           :expirable,
           :password_expirable,
           :password_archivable,
           :two_factor_authenticatable,
           :two_factor_backupable,
           password_length: 10..128,
           otp_secret_encryption_key: ENV['ENCRYPTION_KEY'],
           otp_secret_length: 26, # 128 bits keys, per RFC 4226. See GHSA-qjxf-mc72-wjr2
           otp_number_of_backup_codes: 10

    scope :active, -> {
      where(
        arel_table[:active].eq(true).and(
          arel_table[:expired_at].eq(nil).
          or(arel_table[:expired_at].gt(Time.current)),
        ).and(
          arel_table[:last_activity_at].eq(nil).
          or(arel_table[:last_activity_at].gt(expire_after.ago)),
        ),
      )
    }

    scope :inactive, -> {
      where(
        arel_table[:active].eq(false).
        or(arel_table[:expired_at].lteq(Time.current)).
        or(arel_table[:last_activity_at].lteq(expire_after.ago)),
      )
    }

    # users that have currently active sessions (either in the warehouse or in HMIS)
    scope :has_recent_activity, -> {
      where(last_activity_at: timeout_in.ago..Time.current).
        where.not(unique_session_id: nil, hmis_unique_session_id: nil)
    }

    # devise-two-factor 6.x reads the Rails-encrypted `otp_secret` column, falling back to
    # this method when it is empty. Existing users' secrets live in the pre-6.x
    # attr_encrypted columns (encrypted_otp_secret/_iv/_salt, aes-256-gcm, per-attribute
    # iv+salt, PBKDF2-HMAC-SHA1); decrypt them here so 2FA keeps working with no data
    # migration. Defined on the class so it overrides the gem's no-op default. See the
    # gem's UPGRADING.md (4.x -> 5.x).
    private def legacy_otp_secret
      return nil unless self[:encrypted_otp_secret]
      return nil unless self.class.otp_secret_encryption_key

      key = self.class.otp_secret_encryption_key
      salt = Base64.decode64(encrypted_otp_secret_salt)
      iv = Base64.decode64(encrypted_otp_secret_iv)
      raw_cipher_text = Base64.decode64(encrypted_otp_secret)
      # aes-256-gcm appends the 16-byte auth tag to the ciphertext
      cipher_text = raw_cipher_text[0..-17]
      auth_tag = raw_cipher_text[-16..]

      cipher = OpenSSL::Cipher.new('aes-256-gcm')
      cipher.decrypt
      cipher.key = OpenSSL::KDF.pbkdf2_hmac(
        key,
        salt: salt,
        iterations: 2000, # the Encryptor gem's default
        length: cipher.key_len,
        hash: 'sha1',
      )
      cipher.iv = iv
      cipher.auth_tag = auth_tag
      cipher.auth_data = ''
      cipher.update(cipher_text) + cipher.final
    end

    # These methods override behavior the `devise` macro injects, and they `super` back into it. They must
    # be defined here, inside `included do`, rather than as plain `DeviseUser` instance/class methods.
    #
    # The `devise` macro above runs while DeviseUser is being included into the host class, so it inserts
    # the Devise modules *above* DeviseUser in the ancestor chain. A plain `def` in the module body would
    # therefore be shadowed by Devise's own implementation (and `super` would skip our logic). Defining
    # them on the host class itself keeps them below the macro modules so the override wins and `super`
    # reaches Devise.

    def active_for_authentication?
      super && active
    end

    # Enforce a known value is included in the devise salt
    # this allows us to invalidate sessions even though they are stored in redis
    def authenticatable_salt
      base_salt = super
      return base_salt if custom_session_invalidator.blank?

      # Poison the salt to force the user to re-login by changing custom_session_invalidator
      # Make sure the salt isn't changing length
      Digest::SHA256.base64digest("#{base_salt}#{custom_session_invalidator}")[0, base_salt.length]
    end

    # Prevent sending confirmation emails if the user has an open invitation
    def send_reset_password_instructions
      if invitation_token.present?
        errors.add :email, 'There is an open invitation for this account.'
        false
      else
        super
      end
    end

    # Prevent confirming accounts if the user has an open invitation
    def pending_any_confirmation
      if invitation_token.present?
        errors.add :email, 'There is an open invitation for this account.'
        false
      else
        super
      end
    end

    def stale_account?
      # A never-signed-in account has never logged in, so it counts as stale.
      return true if current_sign_in_at.nil?

      current_sign_in_at < self.class.stale_account_threshold
    end

    def future_expiration?
      expired_at.present? && expired_at > Time.current
    end

    def two_factor_enabled?
      otp_secret.present? && otp_required_for_login? && passed_2fa_confirmation?
    end

    def invitation_status
      if invitation_accepted_at.present? || invitation_sent_at.blank?
        :active
      elsif invitation_due_at > Time.now
        :pending_confirmation
      else
        :invitation_expired
      end
    end

    def two_factor_label
      label = Translation.translate('Open Path HMIS Warehouse')
      Rails.env.production? ? label : "#{label} [#{Rails.env}]"
    end

    def two_factor_issuer
      "#{two_factor_label} #{email}"
    end

    # clears all otp secrets
    def reset_two_factor_model_attrs
      self.encrypted_otp_secret = nil
      self.encrypted_otp_secret_iv = nil
      self.encrypted_otp_secret_salt = nil
      self.otp_backup_codes = nil
      self.otp_secret = nil
      self.confirmed_2fa = 0
      self.otp_required_for_login = false
    end

    # ensure we have a secret
    def set_initial_two_factor_secret!
      return if otp_secret.present?

      update(otp_secret: User.generate_otp_secret)
    end

    def confirmation_step
      (confirmed_2fa + 1).ordinalize
    end

    def passed_2fa_confirmation?
      confirmed_2fa.positive?
    end

    def disable_2fa!
      transaction do
        reset_two_factor_model_attrs
        save!
        two_factors_memorized_devices.destroy_all
      end
    end

    def record_failure_and_lock_access_if_exceeded!
      # Due to a bug, failed PWs double increment failed attempts. To
      # compensate, we double the lockout threshold. To match the PW
      # behavior, double up on failures due to OTP
      # https://github.com/tinfoil/devise-two-factor/issues/28
      transaction do
        2.times do # intentional double increment
          increment_failed_attempts
        end
      end
      # outside of transaction since this method sends email
      return unless attempts_exceeded?

      lock_access! unless access_locked?
    end

    def force_logout!
      update_attribute(:custom_session_invalidator, SecureRandom.hex)
    end

    # Dependent on devise expire_password_after being set to a value other than false
    def force_password_reset!
      return false unless password_expiration_enabled?

      # Immediately logout the user
      self.custom_session_invalidator = SecureRandom.hex
      # Force a password change on next login
      need_change_password! # calls save internally

      # Return true to indicate success
      true
    end

    def skip_session_limitable?
      ENV.fetch('SKIP_SESSION_LIMITABLE', false) == 'true'
    end

    # Replaces the session_limitable token only while it still equals +from+, the signing-out session's
    # token, so a session that a newer sign-in displaced cannot sign the newer one out. The check and
    # the write are one statement. A session signed in while session_limitable was skipped holds no token,
    # and rotating would set the column where it was empty. Returns the new token, or nil when nothing changed.
    def rotate_unique_session_id!(from:)
      return if from.nil?

      column = unique_session_id_column
      token = Devise.friendly_token
      token if self.class.where(:id => id, column => from).update_all(column => token) == 1
    end

    # The users column this model's session_limitable token lives in. Named directly rather than
    # through alias_attribute, which Hmis::User uses to point unique_session_id at its own column.
    def unique_session_id_column
      :unique_session_id
    end

    def inactive?
      return true unless active?

      expired?
    end

    # supports admin user management
    # @return [Array] an array of text that describes the status of the account
    def overall_status(current_user)
      return ['Active'] if active_for_authentication?
      return ['Pending invitation confirmation'] if invitation_status == :pending_confirmation

      text = []
      text << 'Invitation expired' if invitation_status == :invitation_expired
      if expired_at?
        text << "Account expired on #{expired_at}"
      elsif expired?
        text << "Account expired due to inactivity. Last activity on #{last_activity_at}"
      else
        text << deactivation_status(current_user)
      end
      text
    end

    private def deactivation_status(user)
      return unless inactive?

      # The PaperTrail versions association has a fixed order with newest last
      version = versions.where(event: 'deactivate').last

      return 'Account deactivated' unless version
      return "Account deactivated on #{version.created_at}" unless user.can_audit_users? || version.whodunnit.blank?

      name = nil
      name = User.find_by(id: version.whodunnit)&.name if version.whodunnit&.to_i&.to_s == version.whodunnit

      return "Account deactivated on #{version.created_at}" unless name

      "Account deactivated by #{name} on #{version.created_at}"
    end
  end
end
