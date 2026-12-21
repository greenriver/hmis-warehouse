###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class Forms::PickListOption < Types::BaseObject
    skip_activity_log
    include Hmis::Concerns::HmisArelHelper

    field :code, String, 'Code for the option', null: false
    field :label, String, 'Label for the option', null: true
    field :secondary_label, String, 'Secondary label, such as project type or CoC code', null: true
    field :group_code, String, 'Code for group that option belongs to, if grouped', null: true
    field :group_label, String, 'Label for group that option belongs to, if grouped', null: true
    field :initial_selected, Boolean, 'Whether option is selected by default', null: true
    field :numeric_value, Integer, 'Numeric value, such as a score', null: true
    field :helper_text, String, 'Helper text/html', null: true
    field :disabled, Boolean, 'Whether the option should be disabled', null: true

    CODE_PATTERN = /^\(([0-9]*)\) /

    def self.options_for_type(pick_list_type, user:, project_id: nil, client_id: nil, household_id: nil)
      result = static_options_for_type(pick_list_type, user: user)
      return result unless result.nil? # check nil so we return an empty array if it was static but there were no options

      project = Hmis::Hud::Project.viewable_by(user).find_by(id: project_id) if project_id.present?
      client = Hmis::Hud::Client.viewable_by(user, client_ids: [client_id]).find_by(id: client_id) if client_id.present?

      case pick_list_type
      when 'COC'
        coc_picklist(project)
      when 'PROJECT'
        Hmis::Hud::Project.viewable_by(user).
          joins(:organization).
          preload(:organization).
          sort_by_option(:organization_and_name).
          map(&:to_pick_list_option)
      when 'ENROLLABLE_PROJECTS'
        Hmis::Hud::Project.viewable_by(user).with_access(user, :can_enroll_clients).
          joins(:organization).
          sort_by_option(:organization_and_name).
          preload(:organization).
          map(&:to_pick_list_option)
      when 'BULK_VOID_CE_PROJECTS'
        return [] unless user.policy_for(Hmis::Ce::Opportunity, policy_type: :ce_opportunity).can_bulk_void_ce_clients?

        Hmis::Hud::Project.ce_bulk_voidable_by(user).
          preload(:organization).
          sort_by_option(:organization_and_name).
          map(&:to_pick_list_option)
      when 'RESIDENTIAL_PROJECTS'
        Hmis::Hud::Project.viewable_by(user).
          # TODO: replace with call to HudUtility once project type groupings are moved there.
          # FIXME: internally our definition of "residential" includes 4 (SO) and 9 (OPH) which
          # are not valid for Residential project affiliations.
          where(project_type: HudHelper.util.residential_project_type_ids).
          preload(:organization).
          sort_by_option(:organization_and_name).
          map(&:to_pick_list_option)
      when 'OPEN_PROJECTS'
        Hmis::Hud::Project.viewable_by(user).open_on_date(Date.current).
          preload(:organization).
          sort_by_option(:organization_and_name).
          map(&:to_pick_list_option)
      when 'CE_ACCESS_POINT_PROJECT_NAMES'
        ce_access_point_project_names_picklist(user)
      when 'OPEN_ORGANIZATION_NAMES'
        open_organization_names_picklist(user)
      when 'ORGANIZATION'
        Hmis::Hud::Organization.viewable_by(user).sort_by_option(:name).map(&:to_pick_list_option)
      when 'PROJECT_GROUP'
        project_group_picklist(user)
      when 'AVAILABLE_SERVICE_TYPES'
        available_service_types_picklist(project)
      when 'AVAILABLE_BULK_SERVICE_TYPES'
        available_service_types_picklist(project, bulk_only: true)
      when 'POSSIBLE_UNIT_TYPES_FOR_PROJECT'
        possible_unit_types_for_project(project)
      when 'AVAILABLE_UNIT_TYPES'
        available_unit_types_for_project(project)
      when 'AVAILABLE_UNITS_FOR_ENROLLMENT'
        available_units_for_enrollment(project, household_id: household_id)
      when 'ADMIN_AVAILABLE_UNITS_FOR_ENROLLMENT'
        admin_available_units_for_enrollment(project, household_id: household_id)
      when 'OPEN_HOH_ENROLLMENTS_FOR_PROJECT'
        open_hoh_enrollments_for_project(project, user: user)
      when 'ENROLLMENTS_FOR_CLIENT'
        enrollments_for_client(client, user: user)
      when 'EXTERNAL_FORM_TYPES_FOR_PROJECT'
        external_form_types_for_project(project)
      when 'ASSESSMENT_NAMES'
        assessment_names(user)
      when 'STAFF_ASSIGNMENT_RELATIONSHIPS'
        staff_assignment_relationships(project)
      when 'ELIGIBLE_STAFF_ASSIGNMENT_USERS'
        eligible_staff_assignment_user_picklist(project)
      when 'ELIGIBLE_REFERRAL_STEP_ASSIGNMENT_USERS'
        eligible_referral_step_assignment_user_picklist(project, user: user)
      when 'PROJECTS_RECEIVING_DIRECT_CE_REFERRALS'
        projects_receiving_direct_ce_referrals(user: user, from_project: project)
      when 'UNIT_GROUPS_FOR_PROJECT_DIRECT_CE_REFERRAL'
        # pass project_id, not project, since we *don't* want to enforce that the user must be able to view this project
        unit_groups_for_project_direct_ce_referral(project_id: project_id, user: user)
      else
        raise "Unknown pick list type: #{pick_list_type}"
      end
    end

    # "Static" pick list options that do not depend on any other data
    def self.static_options_for_type(pick_list_type, user:)
      case pick_list_type
      when 'STATE'
        state_picklist
      when 'GEOCODE'
        geocodes_picklist
      when 'PRIOR_LIVING_SITUATION'
        living_situation_picklist(as: :prior)
      when 'ALL_SERVICE_TYPES'
        all_service_types_picklist(user: user)
      when 'CUSTOM_SERVICE_TYPES'
        custom_service_types_picklist(user: user)
      when 'HUD_SERVICE_TYPES'
        hud_service_types_picklist(user: user)
      when 'ALL_SERVICE_CATEGORIES'
        all_service_categories_picklist(user: user)
      when 'CUSTOM_SERVICE_CATEGORIES'
        custom_service_categories_picklist(user: user)
      when 'HUD_SERVICE_CATEGORIES'
        hud_service_categories_picklist(user: user)
      when 'SUB_TYPE_PROVIDED_3'
        sub_type_provided_picklist(Types::HmisSchema::Enums::Hud::SSVFSubType3, '144:3')
      when 'SUB_TYPE_PROVIDED_4'
        sub_type_provided_picklist(Types::HmisSchema::Enums::Hud::SSVFSubType4, '144:4')
      when 'SUB_TYPE_PROVIDED_5'
        sub_type_provided_picklist(Types::HmisSchema::Enums::Hud::SSVFSubType5, '144:5')
      when 'CURRENT_LIVING_SITUATION'
        living_situation_picklist(as: :current)
      when 'DESTINATION'
        living_situation_picklist(as: :destination)
      when 'AVAILABLE_FILE_TYPES'
        file_tag_picklist
      when 'ALL_UNIT_TYPES'
        # used for referrals between projects
        Hmis::UnitType.order(:description, :id).map(&:to_pick_list_option)
      when 'CE_EVENTS'
        # group CE event types as specified in HUD Data Dictionary
        Types::HmisSchema::Enums::Hud::EventType.values.excluding('INVALID').
          partition { |_k, v| [1, 2, 3, 4].include?(v.value) }.
          map.with_index do |l, idx|
            group = idx.zero? ? 'Access Events' : 'Referral Events'
            l.map do |k, v|
              { code: k, label: v.description.gsub(CODE_PATTERN, ''), group_label: group }
            end
          end.flatten
      when 'USERS', 'AUDITABLE_USERS'
        user_picklist(user)
      when 'ENROLLMENT_AUDIT_EVENT_RECORD_TYPES'
        enrollment_audit_event_record_type_picklist
      when 'CLIENT_AUDIT_EVENT_RECORD_TYPES'
        client_audit_event_record_type_picklist
      when 'PROJECTS_RECEIVING_REFERRALS'
        projects_receiving_referrals(user.hmis_data_source_id)
      when 'PROJECTS_SENDING_DIRECT_CE_REFERRALS'
        projects_sending_direct_ce_referrals(user: user)
      when 'FORM_TYPES'
        visible_form_types_picklist(user: user)
      when 'CREATABLE_FORM_TYPES'
        creatable_form_types_picklist(user: user)
      when 'CONTINUUM_PROJECTS'
        Hmis::Hud::Project.
          where(data_source_id: user.hmis_data_source_id, continuum_project: true).
          preload(:organization).
          sort_by_option(:organization_and_name).
          map(&:to_pick_list_option)
      when 'OTHER_FUNDERS'
        # The Funder column is a string, but the model casts it to an integer, so compare with a quoted string.
        # An integer literal fails in Postgres when prepared statements are off.
        local_funder = Arel::Nodes.build_quoted(HudHelper.util.local_or_other_funding_source.to_s)
        Hmis::Hud::Funder.where(data_source_id: user.hmis_data_source_id).
          where(Hmis::Hud::Funder.arel_table[:Funder].eq(local_funder)).where.not(OtherFunder: nil).
          pluck(:OtherFunder).uniq.sort.map do |other_funder|
            { code: other_funder, label: other_funder }
          end
      when 'CE_WORKFLOW_TEMPLATE_IDENTIFIERS'
        # Unique ce workflow template identifiers that are currently published.
        # Used for configuring which template to use for a resource group
        return [] unless Hmis::Ce.configuration.enabled?

        Hmis::WorkflowDefinition::Template.published.ce.viewable_by(user).
          map do |template|
            { code: template.identifier, label: template.name }
          end
      when 'CE_WORKFLOW_TEMPLATE_IDENTIFIERS_INCLUDING_RETIRED'
        # Unique CE workflow template identifiers, including retired workflows with no currently published version.
        # Used for filtering on existing/historical referrals.
        return [] unless Hmis::Ce.configuration.enabled?

        base_scope = Hmis::WorkflowDefinition::Template.ce.viewable_by(user)
        base_scope.published.or(base_scope.retired).group_by(&:identifier).map do |identifier, templates|
          description = templates.find { |t| t.status.to_sym == :published }&.name || templates.max_by(&:version).name
          { code: identifier, label: description }
        end
      when 'PROJECT_CONFIG_TYPES'
        project_config_types_picklist
      when 'CE_REFERRAL_STATUSES'
        ce_referral_statuses_picklist(user: user)
      end
    end

    def self.project_config_types_picklist
      # Project config types for selection on the Admin Project Config page.
      # Hide options for features that aren't enabled in the installation.
      Types::HmisSchema::Enums::ProjectConfigType.values.map do |key, enum|
        next unless project_config_type_available?(key)

        {
          code: key,
          label: enum.description,
        }
      end.compact
    end

    def self.project_config_type_available?(key)
      case key
      when 'COORDINATED_ENTRY', 'SENDS_DIRECT_CE_REFERRALS'
        Hmis::Ce.configuration.enabled?
      when 'EXTERNAL_FORM_SUBMISSION_NOTIFICATIONS'
        HmisExternalApis::ConsumeExternalFormSubmissionsJob.enabled?
      else
        true
      end
    end

    def self.ce_referral_statuses_picklist(user:)
      # To avoid key collisions, we display only custom statuses in the picklist.
      # In order to achieve the desired behavior, where both custom and default (state machine) statuses appear in the picklist,
      # we need to also duplicate state machine statuses as custom statuses during workflow setup (ce_define_workflows.rake)
      Hmis::Ce::CustomReferralStatus.viewable_by(user).map do |status|
        next if status.key.to_s == 'initialized' # skip initialized, user-facing display for this state is just 'in progress'

        { code: status.key, label: status.name }
      end.compact
    end

    def self.eligible_staff_assignment_user_picklist(project)
      return [] unless project&.staff_assignments_enabled?

      Hmis::User.can_edit_enrollments_for(project).
        order(:last_name, :first_name, :id).
        map(&:to_pick_list_option)
    end

    def self.eligible_referral_step_assignment_user_picklist(project, user:)
      return [] unless Hmis::Ce.configuration.enabled?

      user_scope = Hmis::User.active

      if project.present?
        # Confirm the project has an applicable CE config
        return [] if Hmis::ProjectCeConfig.detect_best_config_for_project(project).blank?

        # These user scopes performantly access a list of all users who can do referral tasks in the project.
        # In general, these scopes should *not* be used for actually authorizing actions; use policies instead.
        # Here, we already checked project is viewable by the current user, so we are only returning users with permissions in the current data source.
        user_scope = user_scope.can_perform_any_referral_tasks_for(project).or(user_scope.can_perform_own_referral_tasks_for(project))
      else
        # If project is not passed, return users who can perform any referral tasks in the data source.
        # (This list is too big, but we don't have a good way to know who is a CE Admin.)
        # This is used by the global Default Contacts dropdowns.
        data_source = GrdaWarehouse::DataSource.find(user.hmis_data_source_id)

        # This logic is based on the AccessGroup's contains_with_inherited scope
        access_group_ids = Hmis::GroupViewableEntity.
          includes_any_entity_in_data_source(data_source).
          pluck(:collection_id)

        # This logic is based on the user permission_for(entity) scopes
        user_ids = Hmis::AccessControl.joins(:role, :access_group, user_group: :users).
          preload(user_group: :user_group_members).
          merge(Hmis::Role.where(can_perform_any_referral_tasks: true)).
          merge(Hmis::AccessGroup.where(id: access_group_ids)).
          select(Hmis::User.arel_table[:id])

        user_scope = user_scope.where(id: user_ids)
      end

      user_scope.
        order(:last_name, :first_name, :id).
        map(&:to_pick_list_option).uniq
    end

    def self.user_picklist(current_user)
      return [] unless current_user&.policy_for(Hmis::User, policy_type: :hmis_user)&.can_view_user_picklist?

      Hmis::User.with_deleted.map do |user|
        {
          code: user.id.to_s,
          label: user.full_name,
          group_code: user.pick_list_group_label, # Group by status (Active/Inactive/Deleted)
          group_label: user.pick_list_group_label,
        }
      end.sort_by { |obj| [obj[:group_label], obj[:label], obj[:code]].join(' ') }
    end

    def self.enrollment_audit_event_record_type_picklist
      [
        [Hmis::Hud::Enrollment],
        [Hmis::Hud::CustomAssessment],
        [Hmis::Hud::CurrentLivingSituation],
        [Hmis::Hud::Service],
        [Hmis::Hud::IncomeBenefit],
        [Hmis::Hud::HealthAndDv],
        [Hmis::Hud::EmploymentEducation],
        [Hmis::Hud::YouthEducationStatus],
        [Hmis::Hud::Disability],
        [Hmis::Hud::Exit],
        [Hmis::Hud::Event, 'CE Event'],
        [Hmis::Hud::Assessment, 'CE Assessment'],
        [Hmis::Hud::CustomDataElement, 'Custom Field'],
        [Hmis::Hud::CustomCaseNote],
      ].map do |model, name|
        model_picklist_item(model: model, name: name)
      end.sort_by { |h| h[:label] }
    end

    def self.client_audit_event_record_type_picklist
      client_audited_models = [
        [Hmis::Hud::Client],
        [Hmis::Hud::CustomClientAddress],
        [Hmis::Hud::CustomClientContactPoint, 'Contact Information'],
        [Hmis::RestrictedRecord, 'Record Restriction'],
      ]
      # If installation has any custom client fields, include a general filter option for them
      has_client_cdes = Hmis::Hud::CustomDataElementDefinition.for_type(Hmis::Hud::Client.sti_name).exists?
      client_audited_models << [Hmis::Hud::CustomDataElement, 'Custom Field'] if has_client_cdes
      client_audited_models.map do |model, name|
        model_picklist_item(model: model, name: name)
      end.sort_by { |h| h[:label] }
    end

    def self.model_picklist_item(model:, name:)
      { code: model.sti_name, label: name || model.name.demodulize.gsub(/^Custom(Client)?/, '').titleize }
    end

    def self.available_unit_types_for_project(project)
      return [] unless project.present?

      units = project.units.unoccupied_on

      # Hash { unit type id => num unoccupied }
      unit_type_to_availability = units.group(:unit_type_id).count

      Hmis::UnitType.order(:description, :id).
        where(id: unit_type_to_availability.keys).
        map(&:to_pick_list_option).
        map do |option|
          num_left = unit_type_to_availability[option[:code].to_i]
          option[:secondary_label] = "#{num_left} available"
          option
        end
    end

    def self.possible_unit_types_for_project(project)
      return [] unless project.present?

      project.possible_unit_types.
        order(:description, :id).
        map(&:to_pick_list_option)
    end

    def self.coc_picklist(selected_project)
      available_codes = if selected_project.present?
        selected_project.project_cocs.pluck(:CoCCode).uniq.map { |code| [code, ::HudHelper.util.cocs[code] || code] }
      else
        ::HudHelper.util.cocs_in_state(GrdaWarehouse::Config.relevant_state_codes)
      end

      available_codes.sort.map do |code, name|
        { code: code, label: "#{code} - #{name}", initial_selected: available_codes.length == 1 }
      end
    end

    def self.geocodes_picklist
      GrdaWarehouse::Config.relevant_state_codes.flat_map do |state|
        Rails.cache.fetch(['GEOCODES', state], expires_in: 1.days) do
          JSON.parse(File.read("drivers/hmis/lib/pick_list_data/geocodes/geocodes-#{state}.json"))
        end.map do |obj|
          {
            code: obj['geocode'],
            label: "#{obj['geocode']} - #{obj['name']}",
            group_label: state,
          }
        end
      end
    end

    def self.state_picklist
      relevant_states = GrdaWarehouse::Config.relevant_state_codes

      Rails.cache.fetch('STATE_OPTION_LIST', expires_in: 1.days) do
        JSON.parse(File.read('drivers/hmis/lib/pick_list_data/states.json'))
      end.map do |obj|
        {
          code: obj['abbreviation'],
          # label: "#{obj['abbreviation']} - #{obj['name']}",
          initial_selected: relevant_states&.size == 1 && obj['abbreviation'] == relevant_states.first,
        }
      end
    end

    # Form types that appear in the Forms admin table, for filtering that table
    def self.visible_form_types_picklist(user:)
      return [] unless user.policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_configure_forms?

      visible_roles = Hmis::Form::Definition.configurable_by(user).latest_versions.distinct.pluck(:role)
      form_types_picklist { |form_type| visible_roles.include?(form_type[:value]) }
    end

    # Form types the user can create, for the dropdown when creating a new form
    def self.creatable_form_types_picklist(user:)
      policy = user.policy_for(Hmis::Form::Definition, policy_type: :form_definition)
      form_types_picklist { |form_type| policy.can_create?(role: form_type[:value]) }
    end

    def self.form_types_picklist(&included)
      Hmis::Form::Definition.form_role_enum_map.members.
        select(&included).
        map { |form_type| { code: form_type[:value], label: form_type[:desc] } }
    end
    private_class_method :form_types_picklist

    def self.hud_service_types_picklist(user:)
      scope = Hmis::Hud::CustomServiceType.in_data_source(user.hmis_data_source_id).hud
      service_types_picklist(scope: scope)
    end

    def self.custom_service_types_picklist(user:)
      scope = Hmis::Hud::CustomServiceType.in_data_source(user.hmis_data_source_id).custom
      service_types_picklist(scope: scope)
    end

    def self.all_service_types_picklist(user:)
      scope = Hmis::Hud::CustomServiceType.in_data_source(user.hmis_data_source_id)
      service_types_picklist(scope: scope)
    end

    def self.service_types_picklist(scope:)
      options = scope.
        preload(:custom_service_category).to_a.
        map(&:to_pick_list_option).
        sort_by { |obj| obj[:group_label] + obj[:label] }

      options[0][:initial_selected] = true if options.size == 1

      options
    end
    private_class_method :service_types_picklist

    def self.hud_service_categories_picklist(user:)
      scope = Hmis::Hud::CustomServiceCategory.in_data_source(user.hmis_data_source_id).hud_only
      service_categories_picklist(scope: scope)
    end

    def self.custom_service_categories_picklist(user:)
      scope = Hmis::Hud::CustomServiceCategory.in_data_source(user.hmis_data_source_id).custom_only
      service_categories_picklist(scope: scope)
    end

    def self.all_service_categories_picklist(user:)
      scope = Hmis::Hud::CustomServiceCategory.in_data_source(user.hmis_data_source_id)
      service_categories_picklist(scope: scope)
    end

    def self.service_categories_picklist(scope:)
      options = scope.to_a.
        map(&:to_pick_list_option).
        sort_by { |obj| obj[:label] }

      options[0][:initial_selected] = true if options.size == 1

      options
    end
    private_class_method :service_categories_picklist

    def self.available_service_types_picklist(project, bulk_only: false)
      return [] unless project.present?

      service_types = project.available_service_types
      service_types = service_types.where(supports_bulk_assignment: true) if bulk_only

      options = service_types.preload(:custom_service_category).to_a.
        map(&:to_pick_list_option).
        sort_by { |obj| obj[:group_label] + obj[:label] }

      options[0][:initial_selected] = true if options.size == 1

      options
    end

    def self.sub_type_provided_picklist(enum_type, type_provided_value)
      options_without_invalid_for_enum(enum_type).
        map do |item|
          parent_key, = Types::HmisSchema::Enums::ServiceTypeProvided.enum_member_for_value(type_provided_value)
          item.merge(code: "#{parent_key}__#{item[:code]}")
        end
    end

    def self.options_without_invalid_for_enum(enum_type)
      enum_type.values.reject { |_key, enum| enum.value.negative? }.map do |key, enum|
        {
          code: key,
          label: enum.description.gsub(CODE_PATTERN, ''),
        }
      end
    end

    def self.living_situation_picklist(as:)
      enum_value_definitions = case as
      when :prior
        Types::HmisSchema::Enums::Hud::PriorLivingSituation.all_enum_value_definitions
      when :current
        Types::HmisSchema::Enums::Hud::CurrentLivingSituation.all_enum_value_definitions
      when :destination
        Types::HmisSchema::Enums::Hud::Destination.all_enum_value_definitions
      end

      [
        [HudHelper.util.situation_homeless_range, :HOMELESS, 'Homeless Situations'],
        [HudHelper.util.situation_institutional_range, :INSTITUTIONAL, 'Institutional Situations'],
        [HudHelper.util.situation_temporary_range, :TEMPORARY, 'Temporary Housing Situations'],
        [HudHelper.util.situation_permanent_range, :PERMANENT, 'Permanent Housing Situations'],
        [HudHelper.util.situation_other_range, :OTHER, 'Other'],
      ].map do |range, group_code, group_label|
        enum_value_definitions.select { |e| range.include? e.value }.map do |enum|
          {
            code: enum.graphql_name,
            label: ::HudHelper.util.living_situation(enum.value),
            group_code: group_code,
            group_label: group_label,
          }
        end
      end.flatten
    end

    def self.file_tag_picklist
      tag_to_option = lambda do |tag|
        {
          code: tag.id,
          label: tag.name,
          group_code: tag.group,
          group_label: tag.group,
        }
      end

      other, file_tags = Hmis::File.all_available_tags.partition { |tag| tag.name == 'Other' }
      picklist = file_tags.
        map { |tag| tag_to_option.call(tag) }.
        compact.
        sort_by { |obj| [obj[:group_label], obj[:label]].join(' ') }

      # Put 'Other' at the end
      picklist << tag_to_option.call(other.first) if other.any?
      picklist.compact
    end

    # This is used for selecting a household for an "outgoing referral"
    def self.open_hoh_enrollments_for_project(project, user:)
      return [] unless project

      enrollments = project.enrollments.viewable_by(user).
        open_excluding_wip.
        heads_of_households.
        preload(:client).
        preload(household: { enrollments: :exit }).
        sort_by_option(:most_recent).
        to_a

      # Avoid an n+1 in the client policy check below
      user.policy_context.preload_client_dependencies(enrollments.map { |en| en.client.id })

      enrollments.map do |en|
        client = en.client
        open_household_size = en.household&.enrollments&.count { |household_enrollment| household_enrollment.exit&.exit_date.nil? } || 0
        other_size = open_household_size - 1 # more than hoh
        desc = other_size.positive? ? "and #{other_size} #{'other'.pluralize(other_size)}" : ''
        name = user.policy_for(client, policy_type: :hmis_client).can_view_name? ? client.brief_name : client.masked_name
        {
          code: en.id,
          label: "#{name} #{desc} (Entered #{en.entry_date.strftime('%m/%d/%Y')})",
        }
      end
    end

    def self.external_form_types_for_project(project)
      return [] unless project

      # External forms can only be enabled by Project-level instances
      Hmis::Form::Instance.for_project(project).active.published.
        with_role(:EXTERNAL_FORM).
        preload(:definition).
        order(:id).
        map(&:to_pick_list_option).uniq
    end

    def self.enrollments_for_client(client, user:)
      return [] unless client

      enrollments = client.enrollments.viewable_by(user).preload(:project, :exit)
      enrollments.sort_by_option(:most_recent).map do |en|
        {
          code: en.id,
          label: "#{en.project.project_name} (#{[en.entry_date.strftime('%m/%d/%Y'), en.exit_date&.strftime('%m/%d/%Y') || 'Active'].join(' - ')})",
        }
      end
    end

    def self.admin_available_units_for_enrollment(project, household_id: nil)
      return [] unless project

      # Return units that are unoccupied/not receiving referrals, AND units already occupied by household members.

      # IDs of units that are unoccupied and not receiving referrals
      available = project.units.unoccupied_on.not_receiving_referrals.pluck(:id)

      # IDs of units that are currently assigned to members of this household
      hh_units = if household_id.present?
        hh_en_ids = project.enrollments.where(household_id: household_id).pluck(:id)
        Hmis::UnitOccupancy.active.joins(:enrollment).where(enrollment_id: hh_en_ids).pluck(:unit_id)
      else
        []
      end

      eligible_units = Hmis::Unit.where(id: available + hh_units)

      eligible_units.preload(:unit_type).
        order(:unit_type_id, :id).
        map do |unit|
          {
            **unit.to_pick_list_option,
            # If unit is already assigned to other members of this household, show that
            secondary_label: hh_units.include?(unit.id) ? 'Assigned to Household' : nil,
            # If household already has some units assigned, select one of them as default
            initial_selected: unit.id == hh_units.first,
          }
        end
    end

    def self.available_units_for_enrollment(project, household_id: nil)
      return [] unless project

      # use picklist that includes all available units including units of other types
      picklist = admin_available_units_for_enrollment(project, household_id: household_id)
      return picklist unless household_id # no household, so no need to filter unit types

      # drop units that have different types
      hh_unit_type_ids = project.enrollments.where(household_id: household_id).map(&:current_unit_type).compact.map(&:id).uniq
      return picklist if hh_unit_type_ids.empty? # household doesn't have a unit type, so no need for further filtering

      # if the household has a unit type, exclude units that don't match
      allowed_unit_type_unit_ids = project.units.where(unit_type_id: hh_unit_type_ids).pluck(:id).to_set
      picklist.filter do |option|
        option[:code].in?(allowed_unit_type_unit_ids)
      end
    end

    def self.assessment_names(user)
      # It's a little odd to combine the "roles" (eg INTAKE) with the identifiers (eg housing_needs_assessment), but
      # we need to do that in order to get the desired behavior. The "Intake" option should show all Intakes,
      # regardless of what form they used.

      # Include every custom assessment definition, regardless of applicability rules in the user's data source.
      # An assessment may have migrated-in legacy data even if it has no rules for future collection.
      # Pick the latest published/retired version of each assessment
      custom_options = Hmis::Form::Definition.in_data_source(user.hmis_data_source_id).
        with_role(:CUSTOM_ASSESSMENT).published_or_retired.
        pluck(:identifier, :title, :version).
        group_by(&:first).values.
        map { |rows| rows.max_by(&:last) }.
        map { |identifier, title, _| { code: identifier, label: title } }.
        sort_by { |opt| opt[:label] }
      # Match label text in the new assessment menu (with "HUD" prefix)
      hud_options = Hmis::Form::Definition::FORM_DATA_COLLECTION_STAGES.excluding(:CUSTOM_ASSESSMENT).map do |role, stage|
        { code: role.to_s, label: "HUD #{HudHelper.util.assessment_name_by_data_collection_stage[stage]}" }
      end

      hud_options + custom_options
    end

    def self.staff_assignment_relationships(project)
      return [] unless project&.staff_assignments_enabled?

      Hmis::StaffAssignmentRelationship.all.map(&:to_pick_list_option)
    end

    # Added to use for CE Assessment AssessmentLocation picklist for a particular customer.
    # Codes are "Project Name (ID)" so that stored values are human-readable but still unique.
    def self.ce_access_point_project_names_picklist(user)
      project_ids = Hmis::Hud::Project.viewable_by(user).
        open_on_date. # Projects that are currently active
        joins(:ce_participations).
        # project has an active CE Participation record where Access Point = Yes
        merge(Hmis::Hud::CeParticipation.active_on_date.access_point).
        distinct.
        pluck(Hmis::Hud::Project.arel_table[:id]) # Pluck project IDs to avoid complexity from the join

      Hmis::Hud::Project.where(id: project_ids).
        preload(:organization).
        sort_by_option(:organization_and_name).
        map do |project|
          project.to_pick_list_option.merge(code: "#{project.project_name} (#{project.id})")
        end
    end

    def self.project_group_picklist(user)
      return [] unless user.policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_manage_form_rules?

      Hmis::ProjectGroup.where(data_source_id: user.hmis_data_source_id).order(:name).map do |group|
        { code: group.id.to_s, label: group.name }
      end
    end

    # Added to use for CE Assessment AssessmentLocation picklist for a particular customer.
    # Codes are "Organization Name (ID)" so that stored values are human-readable but still unique.
    def self.open_organization_names_picklist(user)
      Hmis::Hud::Organization.viewable_by(user).
        joins(:projects).
        merge(Hmis::Hud::Project.open_on_date).
        distinct.
        sort_by_option(:name).
        map do |organization|
          organization.to_pick_list_option.merge(code: "#{organization.organization_name} (#{organization.id})")
        end
    end

    def self.projects_receiving_referrals(data_source_id)
      Hmis::Hud::Project.receiving_legacy_referrals(data_source_id).
        joins(:organization).preload(:organization).
        sort_by_option(:organization_and_name).
        map(&:to_pick_list_option)
    end

    # Projects that an admin can name in a receiving project's "receives direct referrals from"
    # allowlist. Deliberately filtered by neither viewable_by nor open_on_date: reaching the
    # Project Config form already requires the global can_configure_data_collection permission,
    # and PROJECTS_RECEIVING_DIRECT_CE_REFERRALS skips viewable_by for the same reason. Compose
    # either filter here rather than in the scope if that changes.
    def self.projects_sending_direct_ce_referrals(user:)
      return [] unless Hmis::Ce.configuration.enabled?

      Hmis::Hud::Project.sending_direct_ce_referrals(user.hmis_data_source_id).
        preload(:organization).
        sort_by_option(:organization_and_name).
        map(&:to_pick_list_option)
    end

    def self.projects_receiving_direct_ce_referrals(user:, from_project:)
      return [] unless Hmis::Ce.configuration.enabled?
      return [] unless Hmis::ProjectConfig.with_config_type('COORDINATED_ENTRY').
        where(data_source_id: user.hmis_data_source_id).
        any?

      # Load all projects in the data source into memory and iterate through them to call detect_best_config_for_project.
      project_scope = Hmis::Hud::Project.where(data_source: from_project.data_source).
        open_on_date.
        where.not(id: from_project.id).
        preload(:organization).
        sort_by_option(:organization_and_name)

      project_scope.preload(:unit_groups).filter_map do |project|
        next unless project.receives_direct_ce_referrals_from?(from_project)
        next unless project.unit_groups.any?

        project.to_pick_list_option
      end
    end

    def self.unit_groups_for_project_direct_ce_referral(project_id:, user:)
      return [] unless Hmis::Ce.configuration.enabled?
      return [] unless user.can_manage_outgoing_referrals? # at any project

      project = Hmis::Hud::Project.find(project_id)
      return [] unless project.data_source_id == user.hmis_data_source_id
      return [] unless project.receives_direct_ce_referrals?

      project.unit_groups.filter_map do |unit_group|
        # this causes n+1, which is acceptable because the number of unit groups per project is expected to be small
        available_count = unit_group.available_unit_count

        # don't return this unit group if it can't accept direct referrals
        next nil unless unit_group.direct_referral_form_definition.present?

        {
          code: unit_group.id,
          label: unit_group.name,
          secondary_label: "#{available_count} available",
          disabled: available_count.zero?,
        }
      end
    end
  end
end
