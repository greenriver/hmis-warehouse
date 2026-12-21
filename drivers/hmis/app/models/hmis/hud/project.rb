###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Hmis::Hud::Project < Hmis::Hud::Base
  self.table_name = :Project
  self.sequence_name = "public.\"#{table_name}_id_seq\""

  include ::HmisStructure::Project
  include ::Hmis::Hud::Concerns::Shared
  include ::Hmis::Hud::Concerns::FormSubmittable
  include ActiveModel::Dirty

  has_paper_trail(meta: { project_id: :id })

  CONFIDENTIAL_PROJECT_NAME = 'Confidential Project'

  belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource'
  belongs_to :organization, **hmis_relation(:OrganizationID, 'Organization')
  belongs_to :user, **hmis_relation(:UserID, 'User'), optional: true, inverse_of: :projects

  # Affiliations to residential projects. This should only be present if this project is SSO or RRH Services Only.
  has_many :affiliations, **hmis_relation(:ProjectID, 'Affiliation'), inverse_of: :project
  # Affiliations to SSO/RRH SSO projects. This should only be present if this project is residential.
  # NOTE: you can't use hmis_relation for residential project, the keys don't match
  has_many :residential_affiliations, class_name: 'Hmis::Hud::Affiliation', primary_key: ['ProjectID', :data_source_id], foreign_key: ['ResProjectID', :data_source_id]

  # Affiliated SSO/RRH SSO projects
  has_many :affiliated_projects, through: :residential_affiliations, source: :project
  # Affiliated residential projects
  has_many :residential_projects, through: :affiliations

  has_many :hmis_participations, **hmis_relation(:ProjectID, 'HmisParticipation'), inverse_of: :project, dependent: :destroy
  has_many :ce_participations, **hmis_relation(:ProjectID, 'CeParticipation'), inverse_of: :project, dependent: :destroy
  # Enrollments in this Project, including WIP Enrollments
  has_many :enrollments, foreign_key: :project_pk, inverse_of: :project, dependent: :destroy, class_name: 'Hmis::Hud::Enrollment'

  has_many :project_cocs, **hmis_relation(:ProjectID, 'ProjectCoc'), inverse_of: :project, dependent: :destroy
  has_many :inventories, **hmis_relation(:ProjectID, 'Inventory'), inverse_of: :project, dependent: :destroy
  has_many :funders, **hmis_relation(:ProjectID, 'Funder'), inverse_of: :project, dependent: :destroy
  has_many :units, -> { active }, dependent: :destroy
  has_many :unit_groups, dependent: :destroy, class_name: 'Hmis::UnitGroup'
  has_many :unit_type_mappings, dependent: :destroy, class_name: 'Hmis::ProjectUnitTypeMapping'

  has_many :group_viewable_entity_projects
  has_many :group_viewable_entities, through: :group_viewable_entity_projects, source: :group_viewable_entity

  has_many :households, foreign_key: :project_pk, inverse_of: :project
  has_many :custom_assessments, through: :enrollments
  has_many :services, through: :enrollments
  has_many :custom_services, through: :enrollments
  has_many :clients, through: :enrollments
  has_many :hmis_services, through: :enrollments
  has_many :current_living_situations, through: :enrollments
  has_many :project_staff_assignment_configs, class_name: 'Hmis::ProjectStaffAssignmentConfig'
  has_many :ce_opportunities, through: :units, class_name: 'Hmis::Ce::Opportunity', source: :opportunities
  has_many :ce_referrals, class_name: 'Hmis::Ce::Referral', through: :ce_opportunities, source: :referrals
  has_many :ce_match_rules, class_name: 'Hmis::Ce::Match::Rule', as: :owner, dependent: :destroy
  has_many :ce_default_swimlane_assignments, class_name: 'Hmis::Ce::DefaultSwimlaneAssignment', as: :owner, dependent: :destroy

  # All referrals where the source enrollment is in this project. NOT only 'direct' referrals
  has_many :outgoing_ce_referrals, class_name: 'Hmis::Ce::Referral', through: :enrollments, source: :outgoing_ce_referrals

  has_one :warehouse_project, class_name: 'GrdaWarehouse::Hud::Project', foreign_key: :id, primary_key: :id

  accepts_nested_attributes_for :affiliations, allow_destroy: true
  accepts_nested_attributes_for :project_cocs
  accepts_nested_attributes_for :funders
  accepts_nested_attributes_for :hmis_participations
  accepts_nested_attributes_for :ce_participations

  has_and_belongs_to_many :project_groups,
                          class_name: 'Hmis::ProjectGroup',
                          join_table: :hmis_project_project_groups,
                          association_foreign_key: 'hmis_project_group_id'

  validates_with Hmis::Hud::Validators::ProjectValidator

  # Destroy related CE referrals before destroying the project
  before_destroy :destroy_related_ce_referrals

  # hide previous declaration of :viewable_by, we'll use this one
  # Includes any HMIS projects where the user has the can_view_projects permission.
  # Restricts to current data source (user.hmis_data_source_id), @see docs/features/hmis/multi-hmis-support.md
  replace_scope :viewable_by, ->(user) do
    ids = user.viewable_projects.pluck(:id)
    ids += user.viewable_organizations.joins(:projects).pluck(p_t[:id])
    ids += user.viewable_project_groups.joins(:projects).pluck(p_t[:id])
    ids += user.viewable_data_sources.joins(:projects).pluck(p_t[:id])

    where(id: ids, data_source_id: user.hmis_data_source_id)
  end

  # Includes any HMIS projects where the user has the specified permission(s)
  # NOTE: Pass kwarg "mode: :all" if all permissions must be present. Default is 'any'.
  #
  # Permissions are evaluated the same way the policies evaluate them: unioned across the user's roles
  # at each project, with permission requirements applied. Name only the permissions you need — the
  # requirements behind them are resolved for you.
  #
  # WARNING! This will include projects that the user does not have access to view (e.g. they lack can_view_projects)
  scope :with_access, ->(user, *permissions, mode: :any) do
    ids = user.policy_context.project_ids_with_permissions(*permissions, mode: mode)
    where(id: ids, data_source_id: user.hmis_data_source_id)
  end

  scope :with_organization_ids, ->(organization_ids) do
    joins(:organization).where(o_t[:id].in(Array.wrap(organization_ids)))
  end

  scope :in_project_group, ->(project_group_id) do
    project_ids = Hmis::ProjectGroup.project_ids_for(project_group_id)
    project_ids.any? ? where(id: project_ids) : none
  end

  # Always use ProjectType, we shouldn't need overrides since we can change the source data
  scope :with_project_type, ->(project_types) do
    where(ProjectType: project_types)
  end

  scope :with_funders, ->(funders) do
    joins(:funders).where(f_t[:funder].in(funders))
  end

  scope :open_on_date, ->(date = Date.current) do
    on_or_after_start = p_t[:operating_start_date].lteq(date)
    on_or_before_end = p_t[:operating_end_date].eq(nil).or(p_t[:operating_end_date].gteq(date))
    where(on_or_after_start.and(on_or_before_end))
  end

  scope :closed_on_date, ->(date = Date.current) do
    where(p_t[:operating_end_date].lt(date).or(p_t[:operating_start_date].gt(date)))
  end

  scope :with_statuses, ->(statuses) do
    return self if statuses.include?('OPEN') && statuses.include?('CLOSED')
    return open_on_date(Date.current) if statuses.include?('OPEN')
    return closed_on_date(Date.current) if statuses.include?('CLOSED')

    self
  end

  scope :matching_search_term, ->(search_term) do
    return none unless search_term.present?

    search_term = search_term.strip
    query = "%#{search_term.split(/\W+/).join('%')}%"

    where(
      [
        p_t[:ProjectName].matches(query),
        p_t[:project_id].eq(search_term),
        possibly_pk?(search_term) ? p_t[:id].eq(search_term) : nil,
      ].compact.inject(&:or),
    )
  end

  scope :receiving_legacy_referrals, ->(data_source_id) do
    # Find all active instances that enable the Referral functionality, scoped to the given data source
    instance_scope = Hmis::Form::Instance.in_data_source(data_source_id).active.with_role(:REFERRAL).published
    # Find open projects that have an instance that match the criteria, which indicates that the
    # project accepts referrals.

    # We do not check `viewable_by` because providers can refer to projects they can't otherwise view.
    # NOTE: is not optimized, could be refactored if performance is an issue. Used this approach to minimize
    # duplication of project_match logic.
    project_scope = Hmis::Hud::Project.where(data_source_id: data_source_id).open_on_date(Date.current)
    project_scope = project_scope.preload(:project_groups) if instance_scope.any? { |instance| instance.entity_type == Hmis::ProjectGroup.sti_name }
    referral_project_ids = project_scope.select do |project|
      instance_scope.any? { |instance| instance.project_match(project) }
    end.map(&:id)

    where(id: referral_project_ids)
  end

  # Helper scope to fetch projects matching the given `Hmis::ProjectConfig`s
  scope :with_configs, ->(configs) do
    conditions = [
      arel_table[:project_type].in(configs.map(&:project_type)),
      arel_table[:id].in(configs.map(&:project_id)),
      Hmis::Hud::Organization.arel_table[:id].in(configs.map(&:organization_id)),
    ]
    joins(:organization).where(conditions.inject(&:or))
  end

  # Projects that are open and have CE waitlist referrals enabled
  scope :with_ce_waitlists_enabled, -> do
    open_on_date.with_configs(Hmis::ProjectCeConfig.all.filter(&:supports_waitlist_referrals?))
  end

  # Projects that are open and have CE enabled
  scope :with_ce_enabled, -> do
    open_on_date.with_configs(Hmis::ProjectCeConfig.all)
  end

  # Projects that are configured to originate direct CE referrals.
  # Takes a data source because `with_configs` matches on `project_type`, which is a HUD enum
  # value that is not unique across data sources. Scoping only the project side would still let a
  # project-type-scoped config in another data source decide who counts as a sender here.
  scope :sending_direct_ce_referrals, ->(data_source_id) do
    configs = Hmis::ProjectSendsDirectCeReferralsConfig.where(data_source_id: data_source_id).to_a

    where(data_source_id: data_source_id).with_configs(configs)
  end

  SORT_OPTIONS = [:organization_and_name, :name].freeze

  SORT_OPTION_DESCRIPTIONS = {
    organization_and_name: 'Organization and Name',
    name: 'Name',
  }.freeze

  HudHelper.util.residential_project_type_numbers_by_code.each do |k, v|
    scope k, -> { where(project_type: v) }
    define_method "#{k}?" do
      v.include? project_type
    end
  end

  def self.sort_by_option(option)
    raise NotImplementedError unless SORT_OPTIONS.include?(option)

    case option
    when :name
      order(:ProjectName)
    when :organization_and_name
      joins(:organization).order(o_t[:OrganizationName], p_t[:ProjectName], id: :desc)
    else
      raise NotImplementedError
    end
  end

  def self.apply_filters(input)
    Hmis::Filter::ProjectFilter.new(input).filter_scope(self)
  end

  def receives_legacy_referrals?
    Hmis::Form::Instance.in_data_source(data_source_id).active.published.with_role(:REFERRAL).any? { |instance| instance.project_match(self) }
  end

  def receives_direct_ce_referrals?
    config = Hmis::ProjectCeConfig.detect_best_config_for_project(self)

    config&.receives_direct_referrals?
  end

  def receives_direct_ce_referrals_from?(source_project)
    config = Hmis::ProjectCeConfig.detect_best_config_for_project(self)
    return false unless config&.receives_direct_referrals?
    return true unless config.receives_direct_referrals_from.present? # no projects specified, so accept from all

    config.receives_direct_referrals_from.include?(source_project.id)
  end

  def services_only_rrh?
    # Project Type PH-RRH (13) with RRHSubType 'RRH: Services Only' (1) indicate that the project only provides services
    project_type == 13 && rrh_sub_type == 1
  end

  # Whether Enrollments are allowed to have EntryDate==ExitDate in this project.
  # HUD specifies that certain Residential projects do not allow same-day exits.
  def allows_same_day_exit?
    if services_only_rrh?
      true # RRH-Services-Only projects allow same-day exit
    elsif HudHelper.util.project_type_number_from_code(:so).include?(project_type)
      true # Street Outreach can exit on the same day, even though it belongs to 'residential_project_type_ids'
    elsif HudHelper.util.residential_project_type_ids.include?(project_type)
      false # Residential projects do not allow same-day exit
    else
      true # Non-residential projects allow same-day exit
    end
  end

  def active
    return true unless operating_end_date.present?

    operating_end_date >= Date.current
  end

  def name
    project_name
  end

  def close_related_funders_and_inventory!
    funders.where(end_date: nil).update_all(end_date: operating_end_date)
    inventories.where(inventory_end_date: nil).update_all(inventory_end_date: operating_end_date)
  end

  def to_pick_list_option
    {
      code: id,
      label: project_name,
      secondary_label: HudHelper.util.project_type_brief(project_type),
      group_label: organization.organization_name,
      group_code: organization.id,
    }
  end

  # Data Collection Features that are enabled for this project (e.g. Current Living Situation)
  #
  # Is it enabled?
  #   If ANY data exists for it in this project, even if no active instances exist, then yes.
  #   (This supports both inactive instances and migrated-in data, as well as context changes such as change in HoH)
  #
  # Who is data collected about?
  #   Choose the "best" instance – IE the one that would actually be selected
  #   when creating a new record – and return the data_collected_about on it.
  #
  # Returns an OpenStruct that is resolved by the DataCollectionFeature GQL type.
  def data_collection_features
    # Create OpenStruct for each enabled feature
    Hmis::Form::Definition::DATA_COLLECTION_FEATURE_ROLES.map do |role|
      instance_scope = Hmis::Form::Instance.in_data_source(data_source_id).with_role(role).active.published
      # Service instances must specify a service type or category.
      instance_scope = instance_scope.for_services if role == :SERVICE

      # Choose the "best" instance, i.e. the one that would actually be selected when recording new data.
      # We need to do this so that we can accurately set "data collected about" based on the most applicable form.
      best_instance = instance_scope.detect_best_instance_for_project(project: self)

      # (Side note: For SERVICE specifically, there's really no such thing as a "best" instance in this context
      # without a service type. As long as there is ANY instance, the data collection feature is enabled. But we don't
      # need to worry about the fact that "best" instance chosen here might not actually be the most specific.)

      has_any_data = case role
      when :CURRENT_LIVING_SITUATION
        current_living_situations.exists?
      when :SERVICE
        custom_services.exists? || services.exists?
      when :CE_EVENT
        false # Only resolved on enrollments. Would need to update this logic if we resolve CE events on projects
      when :CE_ASSESSMENT
        false # Only resolved on enrollments. Would need to update this logic if we resolve CE assessments on projects
      when :CASE_NOTE
        false # Only resolved on enrollments. Would need to update this logic if we resolve case notes on projects
      when :REFERRAL
        # Referrals are a special case, the Data Collection Feature is not really used in the frontend. Appearance of
        # this feature is gated based on permission instead. However, just for consistency we still return has_any_data
        external_referral_postings.exists?
      when :REFERRAL_REQUEST
        external_referral_requests.exists? # Also a special case, see above
      when :EXTERNAL_FORM
        false # Relies on instances only; see comment in HmisSchema::Project.external_form_submissions
      else
        raise "Unexpected data collection feature role: #{role}"
      end

      next unless best_instance || has_any_data

      OpenStruct.new(
        role: role.to_s,
        id: [id, role, best_instance&.id].join(':'), # Unique ID for Apollo caching
        legacy: has_any_data && !best_instance,
        data_collected_about: best_instance&.data_collected_about || 'ALL_CLIENTS', # Doesn't really matter for legacy
        instance: best_instance, # just for testing
      )
    end.compact
  end

  def staff_assignments_enabled?
    Hmis::ProjectStaffAssignmentConfig.detect_best_config_for_project(self).present?
  end

  def should_auto_enter?
    Hmis::ProjectAutoEnterConfig.detect_best_config_for_project(self).present?
  end

  def auto_exit_enabled?
    Hmis::ProjectAutoExitConfig.detect_best_config_for_project(self).present?
  end

  def auto_exit_days_threshold
    config = Hmis::ProjectAutoExitConfig.detect_best_config_for_project(self)
    config&.length_of_absence_days
  end

  # Service types that are collected in this project. They are collected if they have an active form definition and instance.
  def available_service_types
    # Find form rules for services that are applicable to this project
    ids = Hmis::Form::Instance.for_services.
      active.
      for_project_through_entities(self).
      joins(:definition).
      where(fd_t[:role].eq(:SERVICE).and(fd_t[:status].eq(Hmis::Form::Definition::PUBLISHED))).
      pluck(:custom_service_type_id, :custom_service_category_id)

    type_matches = cst_t[:id].in(ids.map(&:first))
    category_matches = cst_t[:custom_service_category_id].in(ids.map(&:last))

    Hmis::Hud::CustomServiceType.
      # Filtering on DS is a secondary guard; Instance already validates that if it has a service type or category, it must be in the same data source.
      in_data_source(data_source_id).
      where(type_matches.or(category_matches))
  end

  # Occurrence Point Form Instances that are enabled for this project (e.g. Move In Date form)
  def occurrence_point_form_instances
    Hmis::Form::OccurrencePointFormCollection.new.for_project(self)
  end

  def uniq_coc_codes
    @uniq_coc_codes ||= project_cocs.pluck(:CoCCode).uniq.compact_blank.sort
  end

  # Determine and validate CoC Code, which is needed for creating new Enrollments
  def determine_coc_code(coc_code_arg:)
    # If project has exactly 1 CoC code, always use that
    return uniq_coc_codes.first if uniq_coc_codes.size == 1

    raise 'CoC Code required for project' unless coc_code_arg
    raise "Invalid CoC Code #{coc_code_arg} for project" unless uniq_coc_codes.include?(coc_code_arg)

    coc_code_arg
  end

  def possible_unit_types
    unit_type_scope = Hmis::UnitType.all

    # Only return types that are "mapped" for this project. If there are
    # no mappings it should return all unit types, which is the default behavior.
    unit_type_ids = unit_type_mappings.active.pluck(:unit_type_id)
    if unit_type_ids.any?
      unit_type_ids += units.distinct.pluck(:unit_type_id) # include unit types for existing units
      unit_type_scope = unit_type_scope.where(id: unit_type_ids)
    end

    unit_type_scope
  end

  private

  # Destroy CE referrals that are associated with this project's opportunities.
  # This is needed as a workaround to the fact that opportunities are not destroyed when their unit is destroyed.
  def destroy_related_ce_referrals
    ce_referrals.each(&:destroy!)
  end

  # Extensions from drivers — see docs/architecture/08-concepts/08-3-driver-module-pattern.md
  include HmisExternalApis::Hmis::Hud::ProjectExtension
end
