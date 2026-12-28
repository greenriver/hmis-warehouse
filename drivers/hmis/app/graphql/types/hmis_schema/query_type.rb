###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::QueryType < Types::BaseObject
    skip_activity_log

    # From generated QueryType:
    # Add `node(id: ID!) and `nodes(ids: [ID!]!)`
    include GraphQL::Types::Relay::HasNodeField
    include GraphQL::Types::Relay::HasNodesField
    include Types::HmisSchema::HasProjects
    include Types::HmisSchema::HasOrganizations
    include Types::HmisSchema::HasClients
    include Types::HmisSchema::HasApplicationUsers
    include Types::HmisSchema::HasReferralPostings
    include Types::HmisSchema::HasCeOpportunities
    include Types::HmisSchema::HasCeReferrals
    include Types::HmisSchema::HasCeDefaultContacts
    include Types::Admin::HasFormRules
    include ::Hmis::Concerns::HmisArelHelper

    projects_field :projects

    def projects(**args)
      resolve_projects(Hmis::Hud::Project.all, **args)
    end

    organizations_field :organizations

    def organizations(**args)
      resolve_organizations(Hmis::Hud::Organization.all, **args)
    end

    clients_field :client_search, 'Search for clients' do |field|
      field.argument :input, Types::HmisSchema::ClientSearchInput, required: true
    end

    def client_search(input:, **args)
      # ensure that client search has sufficient search criteria, so as not to allow exposing all clients at once.
      # caller must use some search criteria, OR a service filter by project to limit results (used in Bulk Services)
      has_search_term = input.to_h.values.compact_blank.any?
      has_service_filter = args[:filters]&.service_in_range&.project_id.present?
      raise 'Invalid search. At least 1 search param is required.' unless has_search_term || has_service_filter

      persist_client_search_query(input.to_h)

      # if the search should also sort by rank
      sorted = args[:sort_order] == :best_match
      search_scope = Hmis::Hud::Client.client_search(
        input: input.to_params,
        user: current_user,
        sorted: sorted,
      )
      resolve_clients(search_scope, **args)
    end

    field :persisted_client_search_params, Types::HmisSchema::ClientSearchParams, 'Persisted search params lookup', null: true do
      argument :id, ID, required: true
    end
    def persisted_client_search_params(id:)
      # Only return the requested search query if it is viewable by the current user
      Hmis::ClientSearchQuery.viewable_by(current_user).find_by(id: id)
    end

    clients_field :client_omni_search, 'Client omnisearch' do |field|
      field.argument :text_search, String, 'Omnisearch string', required: true
    end

    def client_omni_search(text_search:)
      persist_client_search_query({ 'text_search' => text_search })

      Hmis::Hud::Client.searchable_to_matching(current_user, text_search).
        matching_search_term(text_search).
        sort_by_option(:recently_added)
    end

    field :client, Types::HmisSchema::Client, 'Client lookup', null: true do
      argument :id, ID, required: true
    end

    def client(id:)
      Hmis::Hud::Client.visible_to(current_user, client_ids: [id]).find_by(id: id)
    end

    field :enrollment, Types::HmisSchema::Enrollment, 'Enrollment lookup', null: true do
      argument :id, ID, required: true
    end

    def enrollment(id:)
      Hmis::Hud::Enrollment.viewable_by(current_user).find_by(id: id)
    end

    field :household, Types::HmisSchema::Household, 'Household lookup', null: true do
      argument :id, ID, required: true
    end

    def household(id:)
      Hmis::Hud::Household.viewable_by(current_user).find_by(household_id: id, data_source_id: current_user.hmis_data_source_id)
    end

    field :household_assessments, [Types::HmisSchema::Assessment], 'Get group of assessments that are performed together', null: true do
      argument :household_id, ID, required: true
      argument :assessment_role, Types::Forms::Enums::AssessmentRole, required: true
      argument :assessment_id, ID, required: false
    end

    def household_assessments(household_id:, assessment_role:, assessment_id: nil)
      enrollments = Hmis::Hud::Enrollment.viewable_by(current_user).where(household_id: household_id)
      raise HmisErrors::ApiError, 'Access denied' unless enrollments.present?

      Hmis::Hud::CustomAssessment.group_household_assessments(
        household_enrollments: enrollments,
        assessment_role: assessment_role,
        assessment_id: assessment_id,
        threshold: 3.months,
      )
    end

    field :organization, Types::HmisSchema::Organization, 'Organization lookup', null: true do
      argument :id, ID, required: true
    end

    def organization(id:)
      Hmis::Hud::Organization.viewable_by(current_user).find_by(id: id)
    end

    field :project, Types::HmisSchema::Project, 'Project lookup', null: true do
      argument :id, ID, required: true
    end

    def project(id:)
      Hmis::Hud::Project.viewable_by(current_user).find_by(id: id)
    end

    field :assessment, Types::HmisSchema::Assessment, 'Assessment lookup', null: true do
      argument :id, ID, required: true
    end

    def assessment(id:)
      Hmis::Hud::CustomAssessment.viewable_by(current_user).find_by(id: id)
    end

    field :inventory, Types::HmisSchema::Inventory, 'Inventory lookup', null: true do
      argument :id, ID, required: true
    end

    def inventory(id:)
      Hmis::Hud::Inventory.viewable_by(current_user).find_by(id: id)
    end

    field :project_coc, Types::HmisSchema::ProjectCoc, 'Project CoC lookup', null: true do
      argument :id, ID, required: true
    end

    def project_coc(id:)
      Hmis::Hud::ProjectCoc.viewable_by(current_user).find_by(id: id)
    end

    field :funder, Types::HmisSchema::Funder, 'Funder lookup', null: true do
      argument :id, ID, required: true
    end

    def funder(id:)
      Hmis::Hud::Funder.viewable_by(current_user).find_by(id: id)
    end

    field :service, Types::HmisSchema::Service, 'Service lookup', null: true do
      argument :id, ID, required: true
    end
    def service(id:)
      Hmis::Hud::HmisService.viewable_by(current_user).with_service_ids(id).take
    end

    field :service_type, Types::HmisSchema::ServiceType, 'Service type lookup', null: true do
      argument :id, ID, required: true
    end
    def service_type(id:)
      Hmis::Hud::CustomServiceType.in_data_source(current_user.hmis_data_source_id).find_by(id: id)
    end

    field :file, Types::HmisSchema::File, null: true do
      argument :id, ID, required: true
    end

    def file(id:)
      Hmis::File.viewable_by(current_user).find_by(id: id)
    end

    field :record_form_definition, Types::Forms::FormDefinition, 'Get the most relevant Form Definition to use for record viewing/editing', null: true do
      argument :role, Types::Forms::Enums::RecordFormRole, required: true
      argument :project_id, ID, required: false, description: 'Optional Project to select the relevant form, and to apply rule filtering (e.g. show/hide questions based on Project applicability)'
      argument :id, ID, required: false, description: 'Form Definition ID, if known'
    end
    def record_form_definition(role:, project_id: nil, id: nil)
      raise 'Not supported, use serviceFormDefinition to look up service forms' if role == 'SERVICE'
      raise 'unexpected role' unless Hmis::Form::Definition::FORM_ROLES.include?(role.to_sym)

      project = Hmis::Hud::Project.find_by(id: project_id) if project_id.present?
      definition_scope = Hmis::Form::Definition.in_data_source(current_user.hmis_data_source_id)
      record = if id
        definition_scope.find(id)
      else
        Hmis::Form::Definition.find_definition_for_role(role, project: project, data_source_id: current_user.hmis_data_source_id)
      end

      # If the frontend is making this query, it's trying to display some data using a form definition,
      # so we try to avoid returning nil. Even if we didn't find a good match (e.g., because the instance is inactive),
      # we return some default "best guess", enabling the application to display the data somehow instead of erroring.
      record ||= definition_scope.published.where(role: role, managed_in_version_control: true).first

      record&.filter_context = { project: project } # Apply project-specific filtering rules. Only relevant for some form types.
      record
    end

    field :assessment_form_definition, Types::Forms::FormDefinition, 'Get the correct Form Definition to use for an assessment, by Role or FormDefinition ID', null: true do
      argument :project_id, ID, required: true, description: 'Project to use for Rule filtering on the definition'
      argument :id, ID, required: false, description: 'Form Definition ID, if known'
      argument :role, Types::Forms::Enums::AssessmentRole, required: false, description: 'Assessment role, if looking up by role'
      argument :assessment_date, GraphQL::Types::ISO8601Date, required: false, description: 'Date to use for Rule filtering on the definition'
      validates required: { one_of: [:id, :role] }
    end
    def assessment_form_definition(project_id:, id: nil, role: nil, assessment_date: nil)
      raise 'id or role required' if id.nil? && role.nil?
      raise 'unexpected role' if role && !Hmis::Form::Definition::ASSESSMENT_FORM_ROLES.include?(role.to_sym)

      project = Hmis::Hud::Project.find(project_id)
      access_denied! unless policy_for(project, policy_type: :hmis_project).can_view_enrollment_details?

      if id
        # If ID is specified, we assume that it's correct for this project.
        record = Hmis::Form::Definition.in_data_source(current_user.hmis_data_source_id).find(id)
      else
        record = Hmis::Form::Definition.find_definition_for_role(role, project: project, data_source_id: current_user.hmis_data_source_id)
      end

      # Set filter context, so that form rules are applied
      record&.filter_context = { project: project, active_date: assessment_date }
      record
    end

    field :service_form_definition, Types::Forms::FormDefinition, 'Get most relevant form definition for the specified service type', null: true do
      argument :service_type_id, ID, required: true
      argument :project_id, ID, required: true
      argument :id, ID, required: false, description: 'Form Definition ID, if known'
    end
    def service_form_definition(service_type_id:, project_id:, id: nil)
      project = Hmis::Hud::Project.find_by(id: project_id)
      raise HmisErrors::ApiError, 'Project not found' unless project.present?

      service_type = Hmis::Hud::CustomServiceType.find_by(id: service_type_id)
      raise HmisErrors::ApiError, 'Service type not found' unless service_type.present?

      definition_scope = Hmis::Form::Definition.in_data_source(current_user.hmis_data_source_id)
      definition = if id
        # If ID is specified, fetch form directly. ID is only provided when editing existing services.
        # Note: It may be a retired form, or a form that is no longer enabled in the project.
        definition_scope.with_role(:SERVICE).find(id)
      else
        # If ID is not specified, determine which form is specified for collecting this Service Type in this Project.
        Hmis::Form::Definition.find_definition_for_service_type(service_type, project: project)
      end

      # Similar to record_form_definition above, we always want to return a definition if we possibly can, so use the
      # default HUD Service form for HUD service types. For Custom service types, return empty because we can't determine which form to use.
      definition ||= definition_scope.with_role(:SERVICE).where(managed_in_version_control: true).first if service_type.hud_service?
      # Add filter context to apply project-specific filtering rules ("custom_rule")
      definition&.filter_context = { project: project }
      definition
    end

    field :static_form_definition, Types::Forms::FormDefinition, null: false do
      argument :role, Types::Forms::Enums::StaticFormRole, required: true
    end
    def static_form_definition(role:)
      # Direct lookup for static form by role. Static forms don't require instances to enable them, since they are always present and non-configurable.
      # Assume that this is exactly 1 definition per static role
      Hmis::Form::Definition.in_data_source(current_user.hmis_data_source_id).order(:id).with_role(role).first!
    end

    field :parsed_form_definition, Types::Forms::FormDefinitionForJsonResult, null: true do
      argument :input, String, required: true
    end
    def parsed_form_definition(input:)
      access_denied! unless policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_configure_forms?

      json = JSON.parse(input)
      errors = Hmis::Form::DefinitionValidator.perform(json, skip_cded_validation: true, data_source_id: current_user.hmis_data_source_id)
      return { errors: errors.map(&:full_message) } if errors.any?

      { definition: json, errors: [] }
    end

    field :pick_list, [Types::Forms::PickListOption], 'Get list of options for pick list', null: false do
      argument :pick_list_type, Types::Forms::Enums::PickListType, required: true
      argument :project_id, ID, required: false
      argument :enrollment_id, ID, required: false
      argument :client_id, ID, required: false
      argument :household_id, ID, required: false
    end
    def pick_list(pick_list_type:, **args)
      Types::Forms::PickListOption.options_for_type(pick_list_type, user: current_user, **args)
    end

    field :current_user, Application::User, null: true

    field :global_feature_flags, Types::HmisSchema::GlobalFeatureFlags, null: false
    def global_feature_flags
      {}
    end

    field :user_dashboard, Types::Application::UserDashboard, null: false
    def user_dashboard
      current_user
    end

    field :access, Types::HmisSchema::RootQueryAccess, null: false
    def access
      {}
    end

    field :referral_posting, Types::HmisSchema::ReferralPosting, null: true do
      argument :id, ID, required: true
    end

    def referral_posting(id:)
      posting = HmisExternalApis::AcHmis::ReferralPosting.viewable_by(current_user).find_by(id: id)

      # User must have access to manage incoming referrals at the project where this posting is referred to
      return unless posting && current_user.can_manage_incoming_referrals_for?(posting.project)

      posting
    end

    referral_postings_field :denied_pending_referral_postings
    def denied_pending_referral_postings(**args)
      raise 'Access denied' unless current_user.can_manage_denied_referrals?

      postings = HmisExternalApis::AcHmis::ReferralPosting.where(status: [:denied_pending_status, :denied_status])

      scoped_referral_postings(postings, **args)
    end

    field :merge_candidates, Types::HmisSchema::ClientMergeCandidate.page_type, null: false
    def merge_candidates
      raise 'Access denied' unless policy_for(Hmis::Hud::Client, policy_type: :hmis_client).can_merge_clients?

      # Find all destination clients that have more than 1 source client in the HMIS
      destination_ids_with_multiple_sources = GrdaWarehouse::WarehouseClient.
        where(data_source_id: current_user.hmis_data_source_id).
        joins(:source). # drop non existent source clients
        group(:destination_id).
        having('count(*) > 1').
        pluck(:destination_id)

      # Resolve each destination client as a ClientMergeCandidate
      Hmis::Hud::Client.where(id: destination_ids_with_multiple_sources)
    end

    application_users_field :application_users
    def application_users(**args)
      user_policy = policy_for(Hmis::User, policy_type: :hmis_user)
      access_denied! unless user_policy.can_index_application_users?

      user_scope = Hmis::User.active.with_hmis_access_in_data_source(current_user.hmis_data_source_id)
      resolve_application_users(user_scope, **args)
    end

    field :user, Types::Application::User, 'User lookup', null: true do
      argument :id, ID, required: true
    end
    def user(id:)
      user_scope = Hmis::User.with_hmis_access_in_data_source(current_user.hmis_data_source_id)
      user = load_ar_scope(scope: user_scope, id: id)
      access_denied! unless user && policy_for(user, policy_type: :hmis_user).can_view?

      user
    end

    field :merge_audit_history, Types::HmisSchema::MergeAuditEvent.page_type, null: false do
      filters_argument Types::HmisSchema::MergeAuditEvent
    end
    def merge_audit_history(filters: nil)
      raise 'Access denied' unless policy_for(Hmis::Hud::Client, policy_type: :hmis_client).can_merge_clients?

      # can_merge_clients is a global permission (not limited to specific clients), but MergeAuditEvent resolves
      # the client record which requires object-level authorization. Filter by viewable_by to prevent authorization failures.
      scope = Hmis::ClientMergeAudit.viewable_by(current_user)
      scope = scope.apply_filters(filters) if filters
      scope.order(merged_at: :desc)
    end

    # AC HMIS Queries

    field :esg_funding_report, [Types::AcHmis::EsgFundingService], null: false do
      argument :client_ids, [ID], required: true
    end

    def esg_funding_report(client_ids:)
      access_denied! unless HmisExternalApis::AcHmis.configuration.esg_funding_report_enabled?

      cst = Hmis::Hud::CustomServiceType.where(name: 'ESG Funding Assistance').first!
      raise HmisErrors::ApiError, 'ESG Funding Assistance service not configured' unless cst.present?

      clients = Hmis::Hud::Client.adults.viewable_by(current_user).where(id: client_ids)

      # NOTE: Purposefully does not call `viewable_by`, as the report must include the full service history
      Hmis::Hud::CustomService.
        joins(:client).
        merge(clients).
        where(custom_service_type: cst, data_source_id: current_user.hmis_data_source_id).
        preload(:project, :client, :organization)
    end

    field :service_types, Types::HmisSchema::ServiceType.page_type, null: false do
      filters_argument HmisSchema::ServiceType
    end
    def service_types(filters: nil)
      access_denied! unless policy_for(Hmis::Hud::CustomServiceType, policy_type: :service_type).can_manage?

      scope = Hmis::Hud::CustomServiceType.in_data_source(current_user.hmis_data_source_id)
      scope = scope.apply_filters(filters) if filters
      scope.order(:name, :id)
    end

    field :form_definition, Types::Forms::FormDefinition, null: true do
      argument :id, ID, required: true
    end
    def form_definition(id:)
      # NOTE: this query is only used for form management. It probably should
      # not be used for the application, because there is no project context passed
      # to the definition.
      definition = Hmis::Form::Definition.in_data_source(current_user.hmis_data_source_id).find_by(id: id)
      return nil unless definition && policy_for(definition, policy_type: :form_definition).can_configure_form?

      definition
    end

    field :external_form_submission, Types::HmisSchema::ExternalFormSubmission, null: true do
      argument :id, ID, required: true
    end
    def external_form_submission(id:)
      raise 'Access denied' unless current_user.can_manage_external_form_submissions?

      HmisExternalApis::ExternalForms::FormSubmission.find(id)
    end

    field :form_identifier, Types::Forms::FormIdentifier, null: true do
      argument :identifier, String, required: true
    end
    def form_identifier(identifier:)
      # return early if the user has no permission to configure forms at all
      access_denied! unless policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_configure_forms?

      definition = Hmis::Form::Definition.configurable_by(current_user).
        latest_versions.where(identifier: identifier).first

      # Return nil (Not Found in the UI) if the user doesn't have permission to access this form
      return nil unless definition && policy_for(definition, policy_type: :form_definition).can_configure_form?

      definition
    end

    field :form_identifiers, Types::Forms::FormIdentifier.page_type, null: false do
      filters_argument Forms::FormIdentifier
    end
    def form_identifiers(filters: nil)
      access_denied! unless policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_configure_forms?

      scope = Hmis::Form::Definition.configurable_by(current_user).latest_versions
      scope = scope.apply_filters(filters) if filters
      # Sort system-managed forms last, because they aren't edited through the config tool. Then sort by most recently updated.
      scope.order(managed_in_version_control: :asc, updated_at: :desc, id: :desc)
    end

    field :project_configs, Types::HmisSchema::ProjectConfig.page_type, null: false do
      filters_argument Types::HmisSchema::ProjectConfig
    end
    def project_configs(filters: nil)
      access_denied! unless policy_for(Hmis::ProjectConfig, policy_type: :project_config).can_view?

      scope = Hmis::ProjectConfig.viewable_by(current_user)
      scope = scope.apply_filters(filters) if filters
      scope.order(created_at: :desc, id: :asc)
    end

    # Either legacy or coordinated entry referrals can use this query.
    # Legacy is expected by default (for backwards compatibility); coordinated entry referrals must pass the referral_mode option
    field :project_can_accept_referral, Boolean, 'Whether the destination project is able to accept a referral for the client(s) belonging to the source enrollment', null: false do
      argument :destination_project_id, ID, required: true
      argument :source_enrollment_id, ID, required: true
      argument :referral_mode, type: HmisSchema::Enums::ReferralMode, required: false, default_value: 'legacy'
    end
    def project_can_accept_referral(destination_project_id:, source_enrollment_id:, referral_mode:)
      source_enrollment = Hmis::Hud::Enrollment.viewable_by(current_user).find(source_enrollment_id)
      access_denied! unless policy_for(source_enrollment.project, policy_type: :hmis_project).can_send_out_direct_referral?

      # This doesn't check viewable_by! Users are able to ask whether the project receiving referrals can accept
      # this client, even if they don't otherwise have permission to view the project or its enrollments.
      # This is an acceptable permission leak because:
      # - it is only available for projects that receive referrals
      # - it is only available to users who can manage outgoing referrals
      # - it doesn't expose any info about the actual enrollment(s), just a yes/no
      project = Hmis::Hud::Project.find_by(id: destination_project_id)

      access_denied! if referral_mode == 'legacy' && !project.receives_legacy_referrals?
      access_denied! if referral_mode == 'coordinated_entry' && !project.receives_direct_ce_referrals_from?(source_enrollment.project)

      # Can't accept the referral if any client in the household has an existing open enrollment in the project.
      personal_ids = source_enrollment.household_members.pluck(:PersonalID)

      # These don't check viewable_by either, see comment above
      return false if project.enrollments.open_including_wip.where(personal_id: personal_ids).exists?
      return false if project.ce_referrals.active.joins(:client).where(client: { personal_id: personal_ids }).exists?

      true
    end

    field :client_detail_forms, [Types::HmisSchema::OccurrencePointForm], null: false, description: 'Custom forms for collecting and/or displaying custom details for a Client (outside of the Client demographics form)'
    def client_detail_forms
      # No authorization required, this just resolves application configuration
      Hmis::Form::Instance.active.with_role(:CLIENT_DETAIL).published.sort_by_option(:form_title).
        includes(:definition).
        map do |instance|
        OpenStruct.new(
          legacy: false,
          definition: instance.definition,
          data_collected_about: instance.data_collected_about || 'ALL_CLIENTS',
        )
      end
    end

    field :ce_referral, Types::HmisSchema::CeReferral, null: true do
      argument :id, ID, required: true
    end

    def ce_referral(id:)
      raise unless Hmis::Ce.configuration.enabled?

      Hmis::Ce::Referral.viewable_by(current_user).find_by(id: id)
    end

    field :direct_referral_form_definition, Types::Forms::FormDefinition, null: true do
      argument :target_unit_group_id, ID, required: true
    end
    def direct_referral_form_definition(target_unit_group_id:)
      access_denied! unless Hmis::Ce.configuration.enabled?

      unit_group = Hmis::UnitGroup.find(target_unit_group_id)
      target_project = unit_group.project # does not need to be viewable by current user
      access_denied! unless target_project.receives_direct_ce_referrals?

      definition = unit_group.direct_referral_form_definition
      raise "Form definition for direct referrals invalid or not found. unit group id: #{target_unit_group_id}" unless definition

      definition
    end

    field :ce_opportunity, HmisSchema::CeOpportunity, null: true do
      argument :id, ID, required: true
    end

    def ce_opportunity(id:)
      raise unless Hmis::Ce.configuration.enabled?

      Hmis::Ce::Opportunity.viewable_by(current_user).find_by(id: id)
    end

    field :ce_referral_step, HmisSchema::CeReferralStep, null: true do
      argument :id, ID, required: true
    end
    def ce_referral_step(id:)
      raise unless Hmis::Ce.configuration.enabled?

      step = Hmis::WorkflowExecution::Step.find(id)

      # Referral permission governs step viewing permission. If you can view a referral, you can view all its steps.
      referral = Hmis::Ce::Referral.viewable_by(current_user).find_by(workflow_instance: step.instance)
      access_denied! unless referral

      step
    end

    # All CE opportunities the user can view, resolved on admin page
    ce_opportunities_field
    def ce_opportunities(**args)
      access_denied! unless current_user.can_administrate_coordinated_entry?

      resolve_ce_opportunities(Hmis::Ce::Opportunity.viewable_by(current_user), **args)
    end

    # Omit assigned_to_user for now. Enabling it will require a frontend change to map the filter to a user picklist
    ce_referrals_field(filter_args: { omit: [:assigned_to_user], type_name: 'CeReferral' })
    def ce_referrals(**args)
      # Persist text search for top-level CE Referrals URL restore only.
      # Nested ce_referrals resolvers do not call this method, so they won't create search rows.
      search_term = args[:filters]&.search_term.to_s.strip
      persist_client_search_query({ 'text_search' => search_term }) if search_term.present?

      resolve_ce_referrals(Hmis::Ce::Referral.viewable_by(current_user), **args)
    end

    field :workspaces, [HmisSchema::Workspace], null: false do
      argument :applies_to, HmisSchema::Enums::WorkspaceAppliesTo, required: true
    end
    def workspaces(applies_to:)
      Hmis::Workspace.active.viewable_by(current_user, for_usage: applies_to).ordered
    end

    field :table_config_lookup, Types::TableConfigLookup, null: false
    def table_config_lookup
      {}
    end

    field :ce_candidate_pool_summary, HmisSchema::CeCandidatePoolSummary, null: false,
                                                                          description: 'Generation and refresh status for active CE candidate pools' do
      argument :project_group_id, ID, required: false
    end
    def ce_candidate_pool_summary(project_group_id: nil)
      access_denied! unless current_user.can_administrate_coordinated_entry?

      { project_group_id: project_group_id }
    end

    # Keep include_search_query_id consistent for CeClient; BaseObject.page_type memoizes its first setting.
    field :ce_clients, HmisSchema::CeClient.page_type(include_search_query_id: true), null: false, description: 'Clients who belong to at least one CE candidate pool', nodes_count: ->(all_nodes) { all_nodes.count(:id) } do
      filters_argument HmisSchema::CeClient
    end
    def ce_clients(filters: nil)
      access_denied! unless current_user.can_administrate_coordinated_entry?

      search_term = filters&.search_term.to_s.strip
      persist_client_search_query({ 'text_search' => search_term }) if search_term.present?

      scope = Hmis::Ce::ClientProxy.for_warehouse_clients.
        joins(ce_match_candidates: :candidate_pool).
        merge(Hmis::Ce::Match::CandidatePool.active).
        distinct

      scope = scope.apply_filters(filters) if filters
      scope = scope.order(:id)
      scope
    end

    field :ce_client, HmisSchema::CeClient, null: true do |field|
      field.argument :id, ID, 'Client Proxy ID', required: true
    end
    def ce_client(id:)
      access_denied! unless current_user.can_administrate_coordinated_entry?

      Hmis::Ce::ClientProxy.find_by(id: id)
    end

    field :ce_swimlanes, [HmisSchema::CeSwimlane], null: false, description: 'All CE swimlanes from published workflow templates'
    def ce_swimlanes
      Hmis::WorkflowDefinition::Swimlane.
        joins(:template).
        merge(Hmis::WorkflowDefinition::Template.ce.published.viewable_by(current_user)).
        order(:name, :id).
        distinct
    end

    ce_default_contacts_field(:global_ce_default_contacts, description: 'Global Coordinated Entry default contacts, grouped by swimlane')
    def global_ce_default_contacts
      data_source = GrdaWarehouse::DataSource.find(current_user.hmis_data_source_id)
      access_denied! unless policy_for(Hmis::Ce::Referral, policy_type: :ce_referral).can_manage_ce_default_contacts?

      resolve_ce_default_contacts(data_source.ce_default_swimlane_assignments)
    end

    field :unit_group, HmisSchema::UnitGroup, null: true do
      argument :id, ID, required: true
    end
    def unit_group(id:)
      Hmis::UnitGroup.viewable_by(current_user).find_by(id: id)
    end

    field :unit_groups, HmisSchema::UnitGroup.page_type, null: false do
      filters_argument HmisSchema::UnitGroup
    end
    def unit_groups(filters: nil)
      scope = Hmis::UnitGroup.viewable_by(current_user)
      scope = scope.apply_filters(filters) if filters.present?
      scope.order(:name, :id)
    end

    field :unit, HmisSchema::Unit, null: true do
      argument :id, ID, required: true
    end
    def unit(id:)
      Hmis::Unit.viewable_by(current_user).find_by(id: id)
    end

    field :ce_match_rule, HmisSchema::CeMatchRule, null: true do
      argument :id, ID, required: true
    end
    def ce_match_rule(id:)
      rule = Hmis::Ce::Match::Rule.find_by(id: id)
      return nil unless rule && policy_for(rule, policy_type: :ce_match_rule).can_view?

      rule
    end

    field :ce_match_rules, HmisSchema::CeMatchRule.page_type, null: false, description: 'Coordinated Entry Match Rules in the current data source.' do
      filters_argument HmisSchema::CeMatchRule
    end
    def ce_match_rules(filters: nil)
      access_denied! unless policy_for(Hmis::Ce::Match::Rule, policy_type: :ce_match_rule).can_manage?

      # TODO(#9337) Support viewing and editing priority schemes
      scope = Hmis::Ce::Match::Rule.in_data_source(current_user.hmis_data_source_id).eligibility_requirement
      scope = scope.apply_filters(filters) if filters.present?
      scope.order(:id)
    end

    field :ce_match_client_fields, [HmisSchema::CeMatchField], null: false, description: 'Client fields available for CE Match Rule expressions.', deprecation_reason: 'Use ceMatchFields(fieldSource: CLIENT)'
    def ce_match_client_fields
      access_denied! unless policy_for(Hmis::Ce::Match::Rule, policy_type: :ce_match_rule).can_manage?

      Hmis::Ce::Match::FieldCatalog.new.client_fields
    end

    field :ce_match_fields, [HmisSchema::CeMatchField], null: false, description: 'Fields available for CE Match Rule expressions. CUSTOM_DATA_ELEMENT fields are scoped to a form, so request those through ceMatchCustomAssessmentFields instead.' do
      argument :field_source, HmisSchema::Enums::CeMatchRuleFieldSource, required: true
    end
    def ce_match_fields(field_source:)
      access_denied! unless policy_for(Hmis::Ce::Match::Rule, policy_type: :ce_match_rule).can_manage?

      catalog = Hmis::Ce::Match::FieldCatalog.new
      case field_source
      when 'CLIENT'
        catalog.client_fields
      when 'PSDE'
        catalog.psde_fields
      when 'HOUSEHOLD'
        catalog.household_fields
      else
        raise HmisErrors::ApiError, "Unsupported CE match field source: #{field_source}"
      end
    end

    field :ce_match_custom_assessment_forms, [Forms::FormDefinition], null: false, description: 'Custom assessment form definitions for use in CE match rule management.'
    def ce_match_custom_assessment_forms
      access_denied! unless policy_for(Hmis::Ce::Match::Rule, policy_type: :ce_match_rule).can_manage?

      Hmis::Form::Definition.
        with_role(:CUSTOM_ASSESSMENT).
        published_or_retired.
        where(data_source_id: current_user.hmis_data_source_id).
        latest_versions.
        order(:title)
    end

    field :ce_match_custom_assessment_fields, [HmisSchema::CeMatchField], null: false, description: 'Fields on the form that are usable as CE Match Rule condition fields.' do
      argument :form_definition_identifier, String, required: true
    end
    def ce_match_custom_assessment_fields(form_definition_identifier:)
      access_denied! unless policy_for(Hmis::Ce::Match::Rule, policy_type: :ce_match_rule).can_manage?

      Hmis::Ce::Match::FieldCatalog.new.custom_assessment_fields_for(
        data_source_id: current_user.hmis_data_source_id,
        form_definition_identifier: form_definition_identifier,
      )
    end
  end
end
