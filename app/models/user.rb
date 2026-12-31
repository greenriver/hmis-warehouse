###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'memery'
class User < ApplicationRecord
  include Memery
  include UserConcern

  # Extensions from drivers — see docs/architecture/08-concepts/08-3-driver-module-pattern.md
  include CasAccess::UserExtension
  include Hmis::UserExtension

  validates :talent_lms_email, format: { with: URI::MailTo::EMAIL_REGEXP }, unless: -> { talent_lms_email.blank? }

  USER_PERMISSION_PREFIX = 'user_permissions'
  USER_PROJECT_ID_PREFIX = "#{USER_PERMISSION_PREFIX}_project_ids".freeze
  EXPIRY_MINUTES = 5

  has_many :user_group_members, dependent: :destroy, inverse_of: :user
  has_many :user_groups, through: :user_group_members, dependent: :destroy
  has_many :access_controls, through: :user_groups
  has_many :collections, through: :access_controls
  has_many :roles, through: :access_controls

  # TODO: START_ACL remove when ACL transition complete
  has_many :access_group_members, dependent: :destroy, inverse_of: :user
  has_many :access_groups, through: :access_group_members
  # END_ACL

  has_many :user_roles, dependent: :destroy, inverse_of: :user
  has_many :legacy_roles, through: :user_roles # TODO: START_ACL remove after ACL migration is complete

  has_many :client_search_queries, class_name: 'GrdaWarehouse::ClientSearchQuery', foreign_key: :created_by_id, dependent: :destroy

  has_many :contacts, class_name: 'GrdaWarehouse::Contact::Base', foreign_key: :user_id
  has_one :system_contact, -> { where(type: 'GrdaWarehouse::Contact::User') }, class_name: 'GrdaWarehouse::Contact::User', foreign_key: :user_id

  has_many :compliance_agreements, class_name: 'GrdaWarehouse::Compliance::Agreement', dependent: :destroy

  accepts_nested_attributes_for :system_contact

  # Ensure system_contact has proper entity attributes before validation
  before_validation :set_system_contact_entity, if: -> { system_contact.present? }

  private def set_system_contact_entity
    system_contact.entity_type = 'User'
    system_contact.entity_id = id
    system_contact.user_id = id
    system_contact.type = 'GrdaWarehouse::Contact::User'
  end

  # load a hash of permission names (e.g. 'can_view_all_reports')
  # to a boolean true if the user has the permission through one
  # of their roles
  def load_effective_permissions
    @load_effective_permissions ||= {}.tap do |h|
      role_source = if using_acls? then roles else legacy_roles end
      role_source.each do |role|
        Role.permissions.each do |permission|
          h[permission] ||= role.send(permission)
        end
      end
    end
  end

  # define helper methods for looking up if this
  # user has an permission through one of its roles
  Role.permissions.each do |permission|
    define_method(permission) do
      @permissions ||= load_effective_permissions
      @permissions[permission] || false
    end

    # Methods for determining if a user has permission
    # e.g. the_user.can_manage_agency?
    define_method("#{permission}?") do
      send(permission)
    end

    # Provide a scope for each permission to get any user who qualifies
    # e.g. User.can_manage_agency
    scope permission, -> do
      roles = Role.where(permission => true)
      legacy = User.joins(:legacy_roles).merge(roles)
      acl = User.joins(:roles).merge(roles)
      where(id: legacy.select(:id)).or(where(id: acl.select(:id)))
    end
  end

  def user_permission_prefix
    "#{USER_PERMISSION_PREFIX}_user_#{id}"
  end

  def collections_for_permission(permission)
    scope = access_controls.joins(:collection, :role).merge(Role.where(permission => true))
    column = Collection.arel_table[:id]
    return scope.pluck(column) if Rails.env.test?

    Rails.cache.fetch("#{user_permission_prefix}_entity_groups_#{permission}", expires_in: EXPIRY_MINUTES.minutes) do
      scope.pluck(column)
    end
  end

  def user_project_id_prefix
    "#{USER_PROJECT_ID_PREFIX}_user_#{id}"
  end

  def populate_external_reporting_permissions!
    # Projects
    permissions = [
      :can_view_assigned_reports,
      :can_view_full_ssn,
      :can_view_full_dob,
      :can_view_client_name,
      :can_view_hiv_status,
    ]
    batch = []
    permissions.each do |permission|
      ids = GrdaWarehouse::Hud::Project.viewable_by(self, permission: permission).pluck(:id)
      batch += ids.uniq.map do |item_id|
        GrdaWarehouse::ExternalReportingProjectPermission.new(user_id: id, email: email, project_id: item_id, permission: permission)
      end
    end
    GrdaWarehouse::ExternalReportingProjectPermission.transaction do
      GrdaWarehouse::ExternalReportingProjectPermission.where(user_id: id).delete_all
      GrdaWarehouse::ExternalReportingProjectPermission.import(batch)
    end

    # Cohorts
    ids = GrdaWarehouse::Cohort.viewable_by(self).pluck(:id)
    batch = ids.uniq.map do |item_id|
      GrdaWarehouse::ExternalReportingCohortPermission.new(user_id: id, email: email, cohort_id: item_id, permission: :can_view_cohorts)
    end

    name_ids = if using_acls?
      GrdaWarehouse::Cohort.viewable_by(self, permission: :can_view_client_name).pluck(:id)
    elsif can_view_client_name?
      ids
    else
      []
    end
    batch += (ids & name_ids).uniq.map do |item_id|
      GrdaWarehouse::ExternalReportingCohortPermission.new(user_id: id, email: email, cohort_id: item_id, permission: :can_view_client_name)
    end

    GrdaWarehouse::ExternalReportingCohortPermission.transaction do
      GrdaWarehouse::ExternalReportingCohortPermission.where(user_id: id).delete_all
      GrdaWarehouse::ExternalReportingCohortPermission.import(batch)
    end
  end

  memoize def viewable_project_ids(context)
    return GrdaWarehouse::Hud::Project.project_ids_viewable_by(self, permission: context) if Rails.env.test?

    Rails.cache.fetch("#{user_project_id_prefix}_#{context}", expires_in: EXPIRY_MINUTES.minutes) do
      GrdaWarehouse::Hud::Project.project_ids_viewable_by(self, permission: context)
    end
  end

  def editable_project_ids
    return GrdaWarehouse::Hud::Project.project_ids_editable_by(self) if Rails.env.test?

    Rails.cache.fetch("#{user_project_id_prefix}_editable", expires_in: EXPIRY_MINUTES.minutes) do
      GrdaWarehouse::Hud::Project.project_ids_editable_by(self)
    end
  end

  def self.clear_cached_permissions
    Rails.cache.delete_matched("#{USER_PERMISSION_PREFIX}*")
  end

  def clear_cached_permissions
    Rails.cache.delete_matched("#{user_permission_prefix}*")
  end

  def self.clear_cached_project_ids
    Rails.cache.delete_matched("#{USER_PROJECT_ID_PREFIX}*")
  end

  def clear_cached_project_ids
    Rails.cache.delete_matched("#{user_project_id_prefix}*")
  end
  # To fetch the list of Controls that grant a user access to a particular set of projects
  # user.access_group_for?('GrdaWarehouse::Hud::Project', 'can_view_projects')
  # To fetch the list of Controls that grant a user access to clients enrolled at as set of projects
  # user.access_group_for?('GrdaWarehouse::Hud::Project', 'can_view_clients')
  # def access_groups_for?(entity_type, perm)
  #   return false unless entity_type.present? && perm.present?
  #   return false unless send("#{perm}?")

  #   role_ids = roles.where(perm => true).pluck(:id)
  #   acs = access_controls.where(access_group_id: access_group_ids, role_id: role_ids)
  #   FIXME, this isn't quite right yet
  #   Controls.where(id: acs.pluck(:access_group_id), entity_type: entity_type)
  # end

  def related_hmis_user(data_source)
    as_hmis_user&.tap { |u| u.update(hmis_data_source_id: data_source.id) }
  end

  def as_hmis_user
    return unless HmisEnforcement.hmis_enabled?

    # memoize so we can make use of memoizations on Hmis::User (@ids_for_relations)
    @hmis_user ||= Hmis::User.find(id)
    @hmis_user
  end

  def can_access_hmis_data_source?(data_source_id)
    as_hmis_user&.can_access_hmis_data_source?(data_source_id)
  end

  # Should the warehouse show this user a link into the HMIS at this data_source?
  def can_sign_in_to_hmis_data_source?(data_source)
    hmis_user = as_hmis_user
    return false unless hmis_user&.can_access_hmis_data_source?(data_source.id)

    hmis_user.hmis_access_error_for(data_source).nil?
  end

  # list any cohort this user has some level of access to
  def cohorts
    GrdaWarehouse::Cohort.where(id: ids_for_relations(:cohort_ids))
  end

  # list any project groups the user has some level of access to
  def project_groups
    GrdaWarehouse::ProjectGroup.where(id: ids_for_relations(:project_group_ids))
  end

  # list any data sources the user has some level of access to
  def data_sources
    GrdaWarehouse::DataSource.where(id: ids_for_relations(:data_source_ids))
  end

  # list any reports the user has some level of access to
  def reports
    GrdaWarehouse::WarehouseReports::ReportDefinition.where(id: ids_for_relations(:report_ids))
  end

  # memoize some id lookups to prevent N+1s
  private def ids_for_relations(relation)
    @ids_for_relations ||= {}
    return @ids_for_relations[relation] if @ids_for_relations.key?(relation)

    # START_ACL cleanup after ACL migration is complete
    @ids_for_relations[relation] = if using_acls?
      collections.flat_map(&relation)
    else
      # access granted via groups + access granted via the user's own access group
      access_groups.flat_map(&relation) + access_group.send(relation)
    end
    # END_ACL
    @ids_for_relations[relation]
  end

  def unique_role_names
    return legacy_roles.map(&:name).uniq unless using_acls?

    roles.map(&:name).uniq
  end

  # Retrieve the user's PII Policy for a specific project. To account for reports where the project record
  # does not exist or did not at the time the report was run, a blank project_id returns AllowPiiPolicy for
  # mode: :browse, and for mode: :download follows GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)
  # (AllowPiiPolicy when the toggle is on, DenyPiiPolicy when it's off).
  #
  # Note: if multiple projects will need retrieving, preloading the policies may be helpful
  # preloaded projects example:
  #   current_user.policy_context.preload_project_dependencies(project_ids)
  #   project_ids.each do |project_id|
  #     pii_policy = current_user.reporting_policy_for_project(project_id)
  #   end
  def reporting_policy_for_project(project_id:, mode: :browse, client_id: nil)
    restricted = policy_context.client_restricted?(client_id)
    allowed = reporting_pii_allowed_in_mode?(mode)

    if project_id.nil?
      policy = allowed ? GrdaWarehouse::AuthPolicies::AllowPiiPolicy.instance : GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance
      return GrdaWarehouse::PiiProvider.restrict(policy, restricted: restricted)
    end

    policy = policy_for(project_id, policy_class: GrdaWarehouse::AuthPolicies::ProjectPiiPolicy) if allowed
    policy ||= GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance
    GrdaWarehouse::PiiProvider.restrict(policy, restricted: restricted)
  end

  # False when report detail rows in this mode must carry no PII, whatever the project role allows.
  def reporting_pii_allowed_in_mode?(mode)
    case mode.to_sym
    when :download
      ::GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)
    when :browse
      true
    else
      raise ArgumentError, "Bad mode #{mode}"
    end
  end

  # Retrieve the user's PII Policy for a specific client (used by reports whose detail rows
  # are client-level, not scoped to a single project — e.g. homeless_summary_report). Delegates
  # to policy_for(client), which resolves to DestinationClientPolicy/SourceClientPolicy based
  # on Client#policy_class.
  def reporting_policy_for_client(client:, mode: :browse)
    return GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance if client.nil?

    allowed = false
    case mode.to_sym
    when :download
      allowed = ::GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)
    when :browse
      allowed = true
    else
      raise ArgumentError, "Bad mode #{mode}"
    end

    policy = policy_for(client) if allowed
    policy ||= GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance
    GrdaWarehouse::PiiProvider.restrict(policy, restricted: policy_context.client_restricted?(client.id))
  end

  # @see docs/features/warehouse/warehouse-auth-policies.md
  memoize def policy_for(resource, policy_class: nil)
    if policy_class
      raise ArgumentError, "policy class not supported: #{policy_class.name}" unless policy_class < GrdaWarehouse::AuthPolicies::BasePolicy

      policy_class.new(resource: resource, context: policy_context)
    else
      raise ArgumentError, "expected #{resource.class.name} to implement policy_class" unless resource.respond_to?(:policy_class)

      resource.policy_class.new(resource: resource, context: policy_context)
    end
  end

  memoize def policy_context
    if using_acls?
      GrdaWarehouse::AuthPolicies::UserAclContext.new(self)
    else
      GrdaWarehouse::AuthPolicies::UserLegacyContext.new(self)
    end
  end

  # View helper for performant access to client details
  # preloaded clients example:
  #   current_user.client_view_accessor.preload_searchable_clients(dest_clients)
  #   dest_clients.each do |client|
  #     puts current_user.client_view_accessor.searchable_clients(client).first
  #   end
  #
  def client_view_accessor
    @client_view_accessor ||= GrdaWarehouse::SourceClientViewAccessor.new(user: self)
  end

  # Get or create the user's system contact for managing alert subscriptions
  def system_contact!
    system_contact || contacts.create!(
      type: 'GrdaWarehouse::Contact::User',
      entity_id: id,
      entity_type: 'User',
      user_id: id,
    )
  end

  # Aggregate all alert subscriptions across all contact types
  def all_alert_subscriptions
    GrdaWarehouse::ContactAlertSubscription.
      joins(:contact).
      where(contacts: { user_id: id }).
      active
  end

  # Check if user is subscribed to a system alert
  def subscribed_to_system_alert?(alert_code)
    system_contact&.subscribed_to?(alert_code) || false
  end

  # Subscribe to a system alert (creates system contact if needed)
  def subscribe_to_system_alert!(alert_code)
    system_contact!.subscribe_to!(alert_code)
  end

  def pending_compliance_requirements
    GrdaWarehouse::Compliance::Requirement.pending_for_user(self)
  end
end
