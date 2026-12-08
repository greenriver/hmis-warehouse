###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Superset
  def self.table_name_prefix
    'superset_'
  end

  def self.superset_base_url
    fqdn = ENV.fetch('FQDN', 'warehouse.openpath.host')
    tokens = fqdn.split('.')
    tokens = [tokens[0], 'superset', tokens[1..]].flatten
    'https://' + ENV.fetch('SUPERSET_FQDN', tokens.join('.'))
  end

  # Ends the Superset session, then returns the browser to `next_url`.
  def self.logout_url(next_url)
    "#{superset_base_url}/logout/?next=#{CGI.escape(next_url)}"
  end

  def self.warehouse_login_url(user = nil)
    return "#{superset_base_url}/login/The%20Warehouse" unless AuthMethod.jwt?

    base_url = superset_base_url
    connector_id = user&.last_connector_id
    return base_url if connector_id.blank?

    # Superset's own oauth2-proxy sidecar only forwards connector_id to Dex when the
    # request hits its /oauth2/sign_in endpoint (per its loginURLParameters config) --
    # not when it's just appended to the app URL. Without this, Dex shows its connector
    # picker instead of sending the user straight to their IdP.
    base_url + Idp::Oauth2ProxySignInPath.call(connector_id: connector_id, redirect_to: '/')
  end

  # The value SUPERSET_ADMIN_PASS is seeded with in the local/dev images. Outside development a
  # password still set to this placeholder means Superset was never really configured, so we treat
  # it as unavailable rather than exposing it with the insecure default.
  INSECURE_DEFAULT_ADMIN_PASS = 'admin'

  def self.available?
    AuthMethod.jwt? ? admin_password_configured? : doorkeeper_app_registered?
  end

  # Under JWT, Superset rides the shared admin credential (see Superset::Api), so it's usable only
  # once that credential is really set: any non-blank value in development, and anything other than
  # the insecure placeholder everywhere else.
  def self.admin_password_configured?
    password = ENV['SUPERSET_ADMIN_PASS']
    return false if password.blank?
    return true if Rails.env.development?

    password != INSECURE_DEFAULT_ADMIN_PASS
  end

  # Under Devise, availability means a Doorkeeper OAuth app is registered for the Superset host.
  def self.doorkeeper_app_registered?
    a_t = Doorkeeper::Application.arel_table
    Doorkeeper::Application.where(a_t[:redirect_uri].matches("%#{superset_base_url}%")).exists?
  end

  def self.available_to_user?(user)
    available? && GrdaWarehouse::WarehouseReports::ReportDefinition.viewable_by(user).where(url: 'superset/warehouse_reports/reports').exists?
  end

  # NOTE: this needs to be kept in sync with
  # https://github.com/greenriver/superset-sync/blob/main/docker/superset/superset_config.py
  def self.available_superset_roles
    api = Superset::Api.new
    return default_roles unless api.available?

    begin
      roles = api.roles['result']&.map { |role| role['name'] } || []
      roles.reject! { |role| ignored_roles.include?(role) }
      roles.presence || default_roles
    rescue Curl::Err::HostResolutionError, JSON::ParserError => e
      UnifiedErrorReporter.call(e, "Error fetching Superset roles: #{e.message}, using default roles")
      default_roles
    end
  end

  DEFAULT_ROLE_NAME = 'Report Runner'
  GREEN_RIVER_ADMIN_ROLE_NAME = 'Green River Admin'
  SUPERSET_ADMIN_ONLY_ROLE_NAMES = [GREEN_RIVER_ADMIN_ROLE_NAME, 'Data - Green River Admin'].freeze
  CUSTOM_ROLE_NAMES = [DEFAULT_ROLE_NAME, GREEN_RIVER_ADMIN_ROLE_NAME, 'Report Creator', 'Warehouse Admin'].freeze
  DEFAULT_PRIVILEGED_DOMAINS = 'greenriver.org,greenriver.com'

  # The Superset role names a user holds after login.
  #
  # NOTE: this needs to be kept in sync with
  # https://github.com/greenriver/superset-sync/blob/main/docker/superset/role_resolution.py
  #
  # Superset drops roles it doesn't know (anything outside CUSTOM_ROLE_NAMES that it hasn't created)
  # and then applies the defaults. We can't see which roles Superset has, so for a user being
  # impersonated (`as_target: true`) we assume only CUSTOM_ROLE_NAMES exist and add the defaults when
  # none of their roles is one of those. That over-reports, which is the safe direction for a guard.
  def self.effective_roles_for(user, as_target: false)
    superset_admin = superset_admin_user?(user.email)
    roles = Array(user.superset_roles).compact_blank.uniq
    roles = fallback_roles_for(superset_admin: superset_admin) if roles.empty?
    roles -= SUPERSET_ADMIN_ONLY_ROLE_NAMES unless superset_admin
    roles |= fallback_roles_for(superset_admin: superset_admin) if as_target && (roles & CUSTOM_ROLE_NAMES).empty?
    roles.presence || [DEFAULT_ROLE_NAME]
  end

  def self.fallback_roles_for(superset_admin:)
    superset_admin ? [DEFAULT_ROLE_NAME, GREEN_RIVER_ADMIN_ROLE_NAME] : [DEFAULT_ROLE_NAME]
  end
  private_class_method :fallback_roles_for

  # Whether Superset lets this user hold SUPERSET_ADMIN_ONLY_ROLE_NAMES. Superset decides this from
  # its own SUPERSET_PRIVILEGED_DOMAINS and SUPERSET_PRIVILEGED_EMAILS, so the warehouse must be given
  # the same values; otherwise effective_roles_for under-reports a target's roles.
  def self.superset_admin_user?(email)
    return false if email.blank?

    email = email.downcase
    return true if privileged_domains.any? { |domain| email.end_with?("@#{domain}") }

    privileged_emails.include?(email)
  end

  # An empty SUPERSET_PRIVILEGED_DOMAINS allows no domains; unset uses DEFAULT_PRIVILEGED_DOMAINS.
  def self.privileged_domains
    env_list(ENV.fetch('SUPERSET_PRIVILEGED_DOMAINS', DEFAULT_PRIVILEGED_DOMAINS))
  end

  def self.privileged_emails
    env_list(ENV.fetch('SUPERSET_PRIVILEGED_EMAILS', ''))
  end

  def self.env_list(value)
    value.split(',').map { |entry| entry.strip.delete_prefix('@').downcase }.compact_blank
  end
  private_class_method :privileged_domains, :privileged_emails, :env_list

  def self.default_roles
    [
      'Green River Admin',
      'Warehouse Admin',
      'Report Creator',
      'Report Runner',
    ].freeze
  end

  def self.ignored_roles
    [
      'Admin',
      'Public',
      'Alpha',
      'Gamma',
      'sql_lab',
      'granter',
    ].freeze
  end
end
