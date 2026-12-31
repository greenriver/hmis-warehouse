###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Hmis::Hud::Enrollment < Hmis::Hud::Base
  self.table_name = :Enrollment
  self.sequence_name = "public.\"#{table_name}_id_seq\""

  include ::HmisStructure::Enrollment
  include ::HmisStructure::EnrollmentAddressPii

  pii_attr :last_zipcode, as: :geo_postal_code

  include ::Hmis::Hud::Concerns::Shared
  include ::HudConcerns::Enrollment
  include ::Hmis::Hud::Concerns::FormSubmittable
  include ::Hmis::Hud::Concerns::ServiceHistoryQueuer

  has_paper_trail(
    meta: {
      enrollment_id: :id,
      client_id: ->(r) { r.client&.id },
      project_id: ->(r) { r.project&.id },
    },
  )

  belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource'

  attr_accessor :in_progress

  delegate :exit_date, to: :exit, allow_nil: true

  # CAUTION: unlike the warehouse models, the HMIS Enrollment-to-Project relationship does not use the HUD ProjectID
  # field. It uses a conventional db PK relationship "Enrollment.project_pk" instead. This allows us to have
  # enrollments in a "WIP" or in-progress state; these wip enrollments have a NULL ProjectID but are still related via
  # the project pk
  belongs_to :project, foreign_key: :project_pk, optional: true, class_name: 'Hmis::Hud::Project'

  has_one :exit, **hmis_enrollment_relation('Exit'), inverse_of: :enrollment, dependent: :destroy

  # HUD services
  has_many :services, **hmis_enrollment_relation('Service'), inverse_of: :enrollment, dependent: :destroy
  has_many :services_ordered_by_date, -> { ordered_by_date }, **hmis_enrollment_relation('Service')

  has_many :bed_nights, -> { bed_nights }, **hmis_enrollment_relation('Service')
  # Custom services
  has_many :custom_services, **hmis_enrollment_relation('CustomService'), inverse_of: :enrollment, dependent: :destroy
  has_many :custom_services_ordered_by_date, -> { order(:date_provided) }, **hmis_enrollment_relation('CustomService')

  has_many :custom_case_notes, **hmis_enrollment_relation('CustomCaseNote'), inverse_of: :enrollment, dependent: :destroy
  has_many :custom_case_notes_with_date_ordered, -> { with_date_ordered }, **hmis_enrollment_relation('CustomCaseNote')

  # All services (combined view of HUD and Custom services)
  has_many :hmis_services, **hmis_enrollment_relation('HmisService'), inverse_of: :enrollment
  has_many(
    :move_in_addresses,
    -> { where(enrollment_address_type: Hmis::Hud::CustomClientAddress::ENROLLMENT_MOVE_IN_TYPE) },
    **hmis_relation(:EnrollmentID, 'CustomClientAddress'),
    inverse_of: :enrollment,
    dependent: :destroy,
  )

  has_many :events, **hmis_enrollment_relation('Event'), inverse_of: :enrollment, dependent: :destroy
  has_many :income_benefits, **hmis_enrollment_relation('IncomeBenefit'), inverse_of: :enrollment, dependent: :destroy
  has_many :disabilities, **hmis_enrollment_relation('Disability'), inverse_of: :enrollment, dependent: :destroy
  has_many :health_and_dvs, **hmis_enrollment_relation('HealthAndDv'), inverse_of: :enrollment, dependent: :destroy

  has_many :current_living_situations, **hmis_enrollment_relation('CurrentLivingSituation'), inverse_of: :enrollment, dependent: :destroy
  has_many :cls_ordered_by_date, -> { order(:information_date) }, **hmis_enrollment_relation('CurrentLivingSituation')

  has_many :employment_educations, **hmis_enrollment_relation('EmploymentEducation'), inverse_of: :enrollment, dependent: :destroy
  has_many :youth_education_statuses, **hmis_enrollment_relation('YouthEducationStatus'), inverse_of: :enrollment, dependent: :destroy

  # CE Assessments
  has_many :assessments, **hmis_enrollment_relation('Assessment'), inverse_of: :enrollment, dependent: :destroy

  # Custom Assessments
  has_many :custom_assessments, **hmis_enrollment_relation('CustomAssessment'), inverse_of: :enrollment, dependent: :destroy
  has_many :custom_assessments_ordered_by_date, -> { order(:assessment_date) }, **hmis_enrollment_relation('CustomAssessment')

  has_one :intake_assessment, -> { intakes }, **hmis_enrollment_relation('CustomAssessment')
  has_one :exit_assessment, -> { exits }, **hmis_enrollment_relation('CustomAssessment')
  has_many :update_assessments, -> { updates }, **hmis_enrollment_relation('CustomAssessment')
  has_many :annual_assessments, -> { annuals }, **hmis_enrollment_relation('CustomAssessment')
  has_many :post_exit_assessments, -> { post_exits }, **hmis_enrollment_relation('CustomAssessment')

  has_many :external_form_submissions, class_name: 'HmisExternalApis::ExternalForms::FormSubmission', dependent: :nullify, inverse_of: :enrollment

  # Files
  has_many :files, class_name: '::Hmis::File', dependent: :destroy, inverse_of: :enrollment

  belongs_to :client, **hmis_relation(:PersonalID, 'Client')
  belongs_to :client_including_deleted, -> { with_deleted }, **hmis_relation(:PersonalID, 'Client'), optional: true # Used for auditing user access

  belongs_to :user, **hmis_relation(:UserID, 'User'), optional: true, inverse_of: :enrollments
  belongs_to :household, **hmis_relation(:HouseholdID, 'Household'), inverse_of: :enrollments, optional: true

  # Unit occupancy
  # All unit occupancies, including historical. @see docs/features/hmis/hmis-units.md For detailed documentation on unit occupancy workflows
  has_many :unit_occupancies, class_name: 'Hmis::UnitOccupancy', inverse_of: :enrollment, dependent: :destroy
  has_one :active_unit_occupancy, -> { active }, class_name: 'Hmis::UnitOccupancy', inverse_of: :enrollment, autosave: true
  has_one :current_unit, through: :active_unit_occupancy, class_name: 'Hmis::Unit', source: :unit
  has_one :current_unit_type, through: :current_unit, class_name: 'Hmis::UnitType', source: :unit_type

  # All referrals where this enrollment is the source enrollment. NOT only 'direct' referrals
  has_many :outgoing_ce_referrals, class_name: 'Hmis::Ce::Referral', foreign_key: :source_enrollment_id, dependent: :destroy
  # The referral that created this enrollment (if any)
  has_one :source_ce_referral, class_name: 'Hmis::Ce::Referral', foreign_key: :target_enrollment_id

  has_many :staff_assignments, class_name: 'Hmis::StaffAssignment', primary_key: [:data_source_id, :HouseholdID], foreign_key: [:data_source_id, :household_id]

  # Cached chronically homeless at entry
  has_one :ch_enrollment, class_name: 'Hmis::ChEnrollment', dependent: :destroy

  accepts_nested_attributes_for :move_in_addresses, allow_destroy: true

  before_validation :set_hud_project_id_from_project_pk_unless_wip, if: :project_pk_changed?
  def set_hud_project_id_from_project_pk_unless_wip
    return unless project_id

    self.project_id = project.project_id
  end

  before_save :set_default_disabling_condition
  private def set_default_disabling_condition
    self.disabling_condition ||= 99
  end

  validates_with Hmis::Hud::Validators::EnrollmentValidator
  validate :client_is_valid, on: :new_client_enrollment_form

  SORT_OPTIONS = [
    :most_recent,
    :household_id,
    :last_name_a_to_z,
    :last_name_z_to_a,
    :first_name_a_to_z,
    :first_name_z_to_a,
    :age_youngest_to_oldest,
    :age_oldest_to_youngest,
  ].freeze

  SORT_OPTION_DESCRIPTIONS = {
    most_recent: 'Most Recent',
    household_id: 'Household ID',
    last_name_a_to_z: 'Last Name: A-Z',
    last_name_z_to_a: 'Last Name: Z-A',
    first_name_a_to_z: 'First Name: A-Z',
    first_name_z_to_a: 'First Name: Z-A',
    age_youngest_to_oldest: 'Age: Youngest to Oldest',
    age_oldest_to_youngest: 'Age: Oldest to Youngest',
  }.freeze

  # Enrollments that the user has full enrollment details access to (e.g. they can see the full Enrollment Dashboard)
  # can_view_enrollment_details requires can_view_project and can_view_clients, which with_access resolves.
  scope :enrollment_details_viewable_by, ->(user) do
    project_ids = Hmis::Hud::Project.with_access(user, :can_view_enrollment_details).select(:id)
    where(project_pk: project_ids)
  end

  # Enrollments that the user has limited enrollment details access to (e.g. they can see that the Enrollments exist on the Client dashboard)
  # can_view_limited_enrollment_details requires can_view_clients, which with_access resolves.
  scope :limited_enrollment_details_viewable_by, ->(user) do
    project_ids = Hmis::Hud::Project.with_access(user, :can_view_limited_enrollment_details).select(:id)
    where(project_pk: project_ids)
  end

  # Enrollments that this user has access to. By default, only returns enrollments that the user has full
  # access to (can_view_enrollment_details).
  #
  # Note: use "replace_scope" hide previous declaration of :viewable_by
  replace_scope :viewable_by, ->(user, include_limited_access_enrollments: false) do
    return enrollment_details_viewable_by(user) unless include_limited_access_enrollments

    # optimization: return early if the user has NO access to enrollments in this data source
    global_policy = user.policy_for(Hmis::Hud::Enrollment, policy_type: :hmis_enrollment)
    return none unless global_policy.can_view? || global_policy.can_view_limited?

    enrollment_details_viewable_by(user).
      or(limited_enrollment_details_viewable_by(user))
  end

  # Includes enrollments that are viewable by the user AND the user has some access to the enrollment's files
  # (regardless if any files exist; regardless if the user has access to confidential or nonconfidential files).
  # Does not include viewable enrollments where the user can only see their "own" files (can_manage_own_client_files),
  # which is checked for separately by the File#viewable_by scope.
  scope :files_viewable_by, ->(user) do
    project_ids = Hmis::Hud::Project.
      # Projects where the user can see enrollment details
      with_access(user, :can_view_enrollment_details).
      # Projects where the user has one of the listed file perms
      with_access(user, :can_view_any_nonconfidential_client_files, :can_view_any_confidential_client_files, mode: :any).
      select(:id)

    where(project_pk: project_ids)
  end

  # Free-text search for Enrollment
  scope :matching_search_term, ->(search_term) do
    search_term.strip!

    record_matches = find_record_id_matches(search_term)
    # Search by client
    return joins(:client).merge(Hmis::Hud::Client.matching_search_term(search_term)) unless record_matches

    # A term can be both a record ID and another client's external ID
    holder_ids = Hmis::Hud::Client.client_ids_for_external_id(search_term)
    return record_matches if holder_ids.empty?

    holder_enrollments = Hmis::Hud::Enrollment.joins(:client).where(Hmis::Hud::Client.arel_table[:id].in(holder_ids))
    # Pluck: a subquery inside the OR makes PostgreSQL scan the whole table
    record_matches.or(where(id: holder_enrollments.pluck(:id)))
  end

  # @param search_term [String] stripped search term
  # @return [ActiveRecord::Relation, nil] enrollments in the current relation matching the term as a
  #   primary key, EnrollmentID or HouseholdID, tried in that order; nil if none match
  def self.find_record_id_matches(search_term)
    alpha_numeric = /[[[:alnum:]]-]+/.match(search_term).try(:[], 0) == search_term

    # If it's a possible PK, check if it's an Enrollment primary key
    if possibly_pk?(search_term)
      matching_enrollments = where(id: search_term.to_i)
      return matching_enrollments if matching_enrollments.exists?
    end

    # The alpha_numeric guard also keeps LIKE wildcards (% and _) out of the search term
    return unless alpha_numeric

    # Check if it's an EnrollmentID
    matching_enrollments = where(enrollment_id: search_term)
    return matching_enrollments if matching_enrollments.exists?

    # Check if it's a Household ID.
    # Both sides are already lowercased, so match case-sensitively: LIKE (unlike ILIKE)
    # can use the lower("HouseholdID") text_pattern_ops index.
    if search_term.size == Hmis::Hud::Household::TRIMMED_HOUSEHOLD_ID_LENGTH
      household_id_prefix_pattern = "#{search_term.downcase}%"
      escape_character = nil
      case_sensitive = true # emits LIKE rather than ILIKE
      household_matches = where(
        e_t[:household_id].lower.matches(
          household_id_prefix_pattern,
          escape_character,
          case_sensitive,
        ),
      )
    end
    household_matches = where(e_t[:household_id].lower.eq(search_term.downcase)) unless household_matches&.exists?
    household_matches if household_matches.exists?
  end

  scope :heads_of_households, -> do
    where(RelationshipToHoH: 1)
  end

  scope :in_progress, -> { where(project_id: nil) }

  scope :not_in_progress, -> { where.not(project_id: nil) }

  scope :with_project_type, ->(project_types) do
    project_pks = Hmis::Hud::Project.where(project_type: project_types).pluck(:id)
    where(project_pk: project_pks)
  end

  scope :with_project, ->(project_pks) do
    where(project_pk: project_pks)
  end

  scope :in_age_group, ->(start_age: 0, end_age: nil) do
    joins(:client).merge(Hmis::Hud::Client.age_group(start_age: start_age, end_age: end_age))
  end

  scope :exited, -> { joins(:exit).where(ex_t[:ExitDate].not_eq(nil)) }
  scope :auto_exited, -> { joins(:exit).merge(Hmis::Hud::Exit.auto_exited.where.not(exit_date: nil)) }
  scope :open_including_wip, -> { left_outer_joins(:exit).where(ex_t[:ExitDate].eq(nil)) }
  scope :open_excluding_wip, -> { left_outer_joins(:exit).where(ex_t[:ExitDate].eq(nil)).not_in_progress }
  scope :incomplete, -> { in_progress }

  scope :bed_night_on_date, ->(date) do
    joins(:bed_nights).where(s_t[:date_provided].eq(date))
  end

  # @param project [Project]
  # @param range [DateRange]
  # enrollments that conflict with an entry/exit date
  # * entry date on exit date is allowed
  # * multiple entry dates on same day are not allowed
  scope :with_conflicting_dates, ->(project:, range:) do
    entry_date = range.begin
    raise unless entry_date

    scope = with_project([project.id])
    exit_date = range.end # maybe nil if endless range
    if exit_date
      scope.left_outer_joins(:exit).
        where(
          e_t[:entry_date].eq(entry_date).
          or(
            e_t[:entry_date].lt(exit_date). # enrollments started before exit date
            and(
              ex_t[:exit_date].gt(entry_date).or(ex_t[:exit_date].eq(nil)),
            ), # enrollments with an exit date after the entry date
          ),
        )
    else
      scope.left_outer_joins(:exit).
        where(
          ex_t[:exit_date].eq(nil). # we already have an open enrollment
          or(ex_t[:exit_date].gt(entry_date)).
          or(e_t[:entry_date].gteq(entry_date)),
        )
    end
  end

  after_create :warehouse_trigger_processing
  after_update :warehouse_trigger_processing

  include ::Hmis::MarkClientAsDirtyBehavior

  def self.sort_by_option(option)
    raise NotImplementedError unless SORT_OPTIONS.include?(option)

    case option
    when :most_recent
      left_outer_joins(:exit).order(
        e_t[:ProjectID].eq(nil).desc, # work-in-progress enrollments
        ex_t[:ExitDate].eq(nil).desc, # active enrollments
        EntryDate: :desc,
        date_created: :desc,
        id: :desc,
      )
    when :household_id
      order(household_id: :asc, date_created: :desc, id: :desc)
    when :last_name_a_to_z
      joins(:client).order(c_t[:last_name].asc.nulls_last, id: :desc)
    when :last_name_z_to_a
      joins(:client).order(c_t[:last_name].desc.nulls_last, id: :desc)
    when :first_name_a_to_z
      joins(:client).order(c_t[:first_name].asc.nulls_last, id: :desc)
    when :first_name_z_to_a
      joins(:client).order(c_t[:first_name].desc.nulls_last, id: :desc)
    when :age_youngest_to_oldest
      joins(:client).order(c_t[:dob].desc.nulls_last, id: :desc)
    when :age_oldest_to_youngest
      joins(:client).order(c_t[:dob].asc.nulls_last, id: :desc)
    else
      raise NotImplementedError
    end
  end

  def self.apply_filters(input)
    Hmis::Filter::EnrollmentFilter.new(input).filter_scope(self)
  end

  def self.generate_household_id
    generate_uuid
  end

  def self.generate_enrollment_id
    generate_uuid
  end

  def self.contact_date_for_entity(entity)
    case entity
    when Hmis::Hud::Service, Hmis::Hud::CustomService
      entity.date_provided
    when Hmis::Hud::CurrentLivingSituation
      entity.information_date
    when Hmis::Hud::CustomAssessment
      entity.assessment_date
    when Hmis::Hud::Enrollment
      entity.entry_date
    when Hmis::Hud::CustomCaseNote
      entity.information_date
    else
      raise "Unknown entity '#{entity.class}'"
    end
  end

  # Data Collection Features that are enabled for this enrollment, thru its project (e.g. Current Living Situation)
  #
  # Is it enabled?
  #   If ANY data exists for it in this enrollment, even if no active instances exist, then yes.
  #   This allows users to see data in the following "legacy" scenarios:
  #   (1) data was previously collected in HMIS, but the rule (Instance) has since been deactivated
  #   (2) data was previously collected for this Enrollment, but is no longer collected because of some change in context (e.g. they are no longer HoH, or the project funder/attributes changed)
  #   (3) data was migrated-in, but has no rule (Instance) to enable it
  #   Data in these categories is considered "legacy" because it's not collected going forward.
  #
  # Who is data collected about?
  #   Choose the "best" instance – IE the one that would actually be selected
  #   when creating a new record – and return the data_collected_about on it.
  #
  # Returns an OpenStruct that is resolved by the DataCollectionFeature GQL type.
  def data_collection_features
    # Create OpenStruct for each enabled feature
    Hmis::Form::Definition::DATA_COLLECTION_FEATURE_ROLES.
      excluding(:REFERRAL, :REFERRAL_REQUEST, :EXTERNAL_FORM). # These are only relevant to projects, not enrollments
      map do |role|
      instance_scope = Hmis::Form::Instance.with_role(role).active.published
      # Service instances must specify a service type or category.
      instance_scope = instance_scope.for_services if role == :SERVICE

      # Choose the "best" instance, i.e. the one that would actually be selected when recording new data.
      # We need to do this so that we can accurately set "data collected about" based on the most applicable form.
      best_instance = instance_scope.detect_best_instance_for_enrollment(enrollment: self)

      has_any_data = case role
      when :CURRENT_LIVING_SITUATION
        current_living_situations.exists?
      when :SERVICE
        custom_services.exists? || services.exists?
      when :CE_EVENT
        events.exists?
      when :CE_ASSESSMENT
        assessments.exists?
      when :CASE_NOTE
        custom_case_notes.exists?
      else
        raise "Unexpected data collection feature role: #{role}"
      end

      next unless best_instance || has_any_data

      OpenStruct.new(
        role: role.to_s,
        id: [id, role, best_instance&.id].join(':'), # Unique ID for Apollo caching
        legacy: has_any_data && !best_instance,
        data_collected_about: best_instance&.data_collected_about || 'ALL_CLIENTS', # Doesn't really matter for legacy
        instance: best_instance, # just for testing, not resolved
      )
    end.compact
  end

  # Occurrence Point Forms that are enabled for this Enrollment.
  # Returns array of OpenStructs, which are resolved by the HmisSchema::OccurrencePointForm GQL type.
  def occurrence_point_forms
    Hmis::Form::OccurrencePointFormCollection.new.for_enrollment(self)
  end

  # Save a new Enrollment.
  # If auto-enter is enabled for the project, save as non-WIP and generate an empty intake assessment.
  # Otherwise, save as WIP.
  def save_new_enrollment!
    raise 'Unexpected: save_new_enrollment called on a persisted enrollment' if persisted?

    if should_auto_enter?
      save_and_auto_enter!
    else
      save_in_progress!
    end
  end

  def should_auto_enter?
    project.should_auto_enter?
  end

  # Save as non-WIP and generate an empty intake assessment.
  #
  # Note: Prefer save_new_enrollment! when starting a new enrollment from ordinary HMIS flows.
  # This method is exposed for special cases where you need auto-enter outside of those guards
  # (e.g. external form review where Client+Enrollment are already saved, or one-off imports that
  # auto-enter in a project without auto-enter enabled).
  def save_and_auto_enter!
    save_not_in_progress!
    build_synthetic_intake_assessment.save!
  end

  def save_in_progress!
    raise 'cannot unset ProjectID on enrollment that is missing project_pk' unless project_pk

    # "WIP" Enrollments have a null ProjectID column, so that they aren't included in reporting.
    self.project_id = nil
    save!(validate: false)
  end
  alias_method :save_in_progress, :save_in_progress!

  def save_not_in_progress!
    # If this enrollment is being moved from WIP=>non-WIP, then set the DateCreated to now. This is to get the desired time for timeliness reports.
    self.date_created = Time.current if persisted? && in_progress?
    # Set ProjectID to the actual HUD ProjectID, to indicate that this is no longer WIP (and can be used in reporting)
    self.project_id = project.project_id
    save!
  end
  alias_method :save_not_in_progress, :save_not_in_progress!

  def in_progress?
    self.ProjectID.nil?
  end

  def exit_in_progress?
    exit.nil? && exit_assessment&.present?
  end

  def head_of_household?
    self.RelationshipToHoH == 1
  end

  def adult?
    client.adult?
  end

  def household_members
    Hmis::Hud::Enrollment.where(household_id: household_id, data_source_id: data_source_id)
  end

  def hoh_entry_date
    household_members.heads_of_households.first&.entry_date
  end

  # Assigns a unit to this enrollment, building a new unit occupancy record. The enrollment must be saved to persist the assignment.
  #
  # This method handles the business logic for unit assignment including:
  # - Validating that the enrollment isn't already assigned to a different unit
  # - Ensuring the unit isn't occupied by a different household
  # - Checking opportunity/referral states to prevent invalid assignments
  # - Tracking unit availability changes
  #
  # @param unit [Hmis::Unit] The unit to assign to this enrollment
  # @param start_date [Date] The date when occupancy begins
  # @param user [Hmis::Hud::User] The user performing the assignment (for audit tracking)
  # @param active_referral [Hmis::Ce::Referral, nil] Optional referral context for the assignment.
  #   This parameter enables the caller to pass the unit's active referral (to avoid caching issues when assigning multiple household members at once).
  #   If not provided, this method will query to check whether the unit has an active referral.
  def assign_unit(unit:, start_date:, user:, active_referral: nil)
    raise "Active referral unit is incorrect #{active_referral.opportunity.unit.id} != #{unit.id}" if active_referral.present? && active_referral.opportunity.unit != unit

    current_occupancy = active_unit_occupancy if active_unit_occupancy&.occupancy_period&.active?
    # ignore: this enrollment is already assigned to this unit
    return if current_occupancy.present? && current_occupancy.unit == unit

    # error: this enrollment is already assigned to a different unit
    raise 'Enrollment is already assigned to a different unit' if current_occupancy.present?

    # error: the unit is occupied by someone who is NOT in this household
    occupants = unit.occupants_on(start_date)
    raise 'Unit is already assigned to a different household' if occupants.where.not(household_id: household_id).present?

    opportunity = active_referral ? active_referral.opportunity : unit.latest_opportunity
    active_referral ||= opportunity&.active_referral
    raise 'Cannot assign directly to a unit receiving referrals' if opportunity&.open?

    if opportunity&.locked?
      # Check if the enrollment being assigned is for the same client that is actively referred to this unit
      is_same_client = active_referral&.client == client
      # Check if the enrollment being assigned belongs to the same household as the active referral's target enrollment
      is_same_household = active_referral&.target_enrollment&.household_id == household_id
      raise 'Cannot assign to a unit with locked opportunity' unless is_same_client || is_same_household
    end

    occupancy = unit_occupancies.build(unit: unit)
    occupancy.build_occupancy_period(
      start_date: start_date,
      end_date: nil,
      user: user,
    )
    occupancy
  end

  def release_unit!(occupancy_end_date = Date.current, user:)
    occupancy = active_unit_occupancy
    # If enrollment isn't assigned to any unit, do nothing
    return if occupancy.nil?
    raise "Missing occupancy period for enrollment #{enrollment.id}" unless occupancy.occupancy_period

    occupancy.occupancy_period.update!(end_date: occupancy_end_date, user: user)
  end

  def unit_occupied_on(date = Date.current)
    Hmis::UnitOccupancy.active(date).where(enrollment: self).first&.unit
  end

  def build_synthetic_intake_assessment
    assessment = Hmis::Hud::CustomAssessment.new(
      CustomAssessmentID: Hmis::Hud::Base.generate_uuid,
      enrollment_id: enrollment_id,
      personal_id: personal_id,
      assessment_date: entry_date,
      user_id: user_id || Hmis::Hud::User.system_user(data_source_id: data_source_id)&.user_id,
      data_source_id: data_source_id,
      data_collection_stage: 1, # Intake
      wip: false,
    )
    # Build a FormProcessor. It has no references since no records are created. It is not necessary
    # to link a Form Definition, because a Form Definition will be selected when/if the form is opened for editing.
    assessment.build_form_processor
    assessment
  end

  # When submitting a new_client_enrollment form, we validate the client too, with the same validation contexts
  private def client_is_valid
    return unless client.present?

    client.valid?([:form_submission, :new_client_enrollment_form])
    errors.merge!(client.errors)
  end

  private def warehouse_trigger_processing
    return unless warehouse_columns_changed?

    invalidate_processing!
    queue_service_history_processing!
  end

  private def warehouse_columns_changed?
    # Re-process when there are changes to any fields used in GrdaWarehouse::Tasks::ServiceHistory rebuild_service_history
    (saved_changes.keys & [
      'EntryDate',
      'ProjectID', # If Enrollment was moved from WIP=>non-WIP, or moved to a different Project
      'HouseholdID', # If Enrollment was moved to a different Household
      'RelationshipToHoH',
      'MoveInDate',
      'LivingSituation',
      'DateDeleted',
    ]).any?
  end

  # Columns that change which enrollments make up a household, or the HoH EntryDate that HouseholdSelector ranks by
  CE_HOUSEHOLD_COLUMNS = ['HouseholdID', 'PersonalID', 'ProjectID', 'EntryDate', 'RelationshipToHoH'].freeze

  # Hmis::MarkClientAsDirtyBehavior hook: this household, plus the previous one if the enrollment moved
  protected def ce_affected_household_keys
    # Soft delete writes DateDeleted via update_columns, so it isn't in saved_changes; check deleted? instead.
    return [] unless deleted? || saved_changes.keys.intersect?(CE_HOUSEHOLD_COLUMNS)

    household_ids = [household_id]
    household_ids << attribute_before_last_save('HouseholdID') if saved_change_to_attribute?('HouseholdID')
    household_ids.compact.uniq.map { |id| [data_source_id, id] }
  end

  # Extensions from drivers — see docs/architecture/08-concepts/08-3-driver-module-pattern.md
  include HmisExternalApis::Hmis::Hud::EnrollmentExtension
end
