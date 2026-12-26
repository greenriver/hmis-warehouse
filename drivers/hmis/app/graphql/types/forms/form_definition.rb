###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class Forms::FormDefinition < Types::BaseObject
    include ::Hmis::Concerns::HmisArelHelper

    skip_activity_log
    description 'FormDefinition'

    include Types::Forms::FormAccess
    include Types::Admin::HasFormRules

    available_filter_options do
      arg :search_term, String
    end

    field :id, ID, null: false
    field :cache_key, ID, null: false
    field :identifier, String, null: false
    # "role" describes the function of this form within the application, such as editing a project.
    # Roles are unique except for custom-assessments and services.
    field :role, Types::Forms::Enums::FormRole, null: false
    field :title, String, null: false
    field :version, ID, null: false
    field :external_form_object_key, String, null: true, description: 'External object key, only present for External Form role'
    field :external_form_public_url, String, null: true, description: 'Public URL the External Form is published to, if the public bucket is configured'
    field :external_form_last_published_at, GraphQL::Types::ISO8601DateTime, null: true, description: 'When this version was last published to its public URL'
    field :supports_save_in_progress, Boolean, null: false
    field :definition, Forms::FormDefinitionJson, null: false
    field :raw_definition, JsonObject, null: false
    field :system, Boolean, null: false
    field :status, HmisSchema::Enums::FormStatus, null: false
    field :date_updated, GraphQL::Types::ISO8601DateTime, null: false, method: :updated_at
    field :date_created, GraphQL::Types::ISO8601DateTime, null: false, method: :created_at
    field :updated_by, Types::Application::User, null: true
    field :project_matches, Types::Forms::ProjectMatch.array_page_type, null: false
    form_rules_field

    def form_rules(**args)
      resolve_form_rules(object.instances, **args)
    end

    # Filtering is implemented within this resolver rather than a separate concern. This
    # gives us convenient to access the lazy batch loader for records (funder, orgs) that
    # we might need to apply filter. Probably the filtering should get moved to it's own
    # class down the road
    def definition
      Hmis::Form::DefinitionItemFilter.perform(
        definition: object.definition,
        project: project,
        project_funders: project_funders,
        active_date: active_date,
        project_group_slugs: -> { project_group_slugs },
        data_source_id: object.data_source_id,
        definition_id: object.id,
      )
    end

    def project_matches
      access_denied! unless policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_manage_form_rules?

      # Returns one match per project that this form applies to. (See InstanceProjectMatch for match ranking logic.)
      # This DOES still return a match for a project if the match is overridden by a more specific rule on another form.
      # For example, if:
      # - Intake form A has a rule that specifies that it's used for all projects
      # - Intake form B has a rule that specifies that it's used for all Emergency Shelter projects
      # - Intake form C has a rule that specifies that it's used for Project X, an ES project
      # ...then forms A and B would still return a match for Project X.

      # Fetching all projects is slow, so here we do it only once and pass the scope to project_matches below.
      project_scope = Hmis::Hud::Project.hmis.where(data_source_id: object.data_source_id)
      instance_scope = object.instances.active

      # If there is a default, then all projects are fair game.
      unless instance_scope.defaults.exists?
        # Otherwise, further refine project_scope down to only projects that could be matched by any of the instances

        matches_any_project = p_t[:id].in(instance_scope.select { |inst| inst.entity_type == 'Hmis::Hud::Project' }.map(&:entity_id))
        matches_any_org = o_t[:id].in(instance_scope.select { |inst| inst.entity_type == 'Hmis::Hud::Organization' }.map(&:entity_id))
        group_instances = instance_scope.select { |inst| inst.entity_type == Hmis::ProjectGroup.sti_name }
        matches_any_project_type = p_t[:project_type].in(instance_scope.map(&:project_type))

        project_filter = matches_any_project.
          or(matches_any_project_type).
          or(matches_any_org)

        if group_instances.any?
          # Only live groups count; the paranoid default scope on ProjectGroup drops soft-deleted ones.
          live_groups = Hmis::ProjectGroup.where(id: group_instances.map(&:entity_id))
          group_project_ids = Hmis::Hud::Project.unscoped.joins(:project_groups).merge(live_groups).select(:id)
          project_filter = project_filter.or(p_t[:id].in(group_project_ids.arel))
        end

        funders = instance_scope.filter_map(&:funder)
        other_funders = instance_scope.filter_map { |inst| inst.other_funder.presence }
        if funders.any? || other_funders.any?
          funder_project_ids = Hmis::Hud::Project.unscoped.joins(:funders).
            where(f_t[:funder].in(funders).or(f_t[:other_funder].in(other_funders))).
            select(:id)
          project_filter = project_filter.or(p_t[:id].in(funder_project_ids.arel))
        end

        project_scope = project_scope.
          joins(:organization).
          where(project_filter)
      end

      # Preload organization. Preload funders or project groups only if any of these rules are funder- or group-based (micro-optimizing)
      project_scope = project_scope.preload(:organization)
      project_scope = project_scope.preload(:project_groups) if instance_scope.find { |inst| inst.entity_type == Hmis::ProjectGroup.sti_name }
      project_scope = project_scope.preload(:funders) if instance_scope.find { |inst| inst.funder.present? || inst.other_funder.present? }

      # Despite all the scope refinement, we still need this second pass with the InstanceProjectMatch,
      # to express the full logic (e.g. "funder AND project type" match), and to get the matches sorted by rank.
      # returns `Hmis::Form::InstanceProjectMatch`
      instance_scope.map { |instance| instance.project_matches(project_scope) }.
        flatten.sort_by(&:sort_key).reverse. # best match last
        map { |match| [match.project.id, match] }. # map per project ID, the later added to the hash (better) matches overwrite the earlier ones
        to_h.values
    end

    def raw_definition
      object.definition
    end

    def cache_key
      [object.id, project&.id, active_date&.strftime('%Y-%m-%d')].join('|')
    end

    def system
      load_ar_association(object, :instances).any?(&:system)
    end

    def updated_by
      load_last_user_from_versions(object)
    end

    def supports_save_in_progress
      object.supports_save_in_progress?
    end

    # Nil until some version of this form has been published to its current key, so we don't link to an empty URL.
    # Checks all versions, since an older version stays live until the new one is published to the public URL.
    # N+1 when resolved for a list of forms; OK because it's only requested for one form at a time (FormIdentifierDetails).
    def external_form_public_url
      return unless object.role == 'EXTERNAL_FORM'

      ever_published = HmisExternalApis::ExternalForms::FormPublication.
        where(definition_id: object.all_versions.select(:id), object_key: object.external_form_object_key).
        exists?
      return unless ever_published

      HmisExternalApis::ExternalForms::Config.public_form_url(object.external_form_object_key)
    end

    def external_form_last_published_at
      return unless object.role == 'EXTERNAL_FORM'

      object.external_form_publications.maximum(:created_at)
    end

    protected

    def project
      object.filter_context&.fetch(:project, nil)
    end

    # Context can optionally include an "active date", so that funder-based rules
    # only consider funders that are active on the specified date.
    def active_date
      object.filter_context&.fetch(:active_date, nil) || Date.current
    end

    # Slugs of the project's groups in the form's data source. Nil without a project, so rules are skipped.
    def project_group_slugs
      return unless project.present?

      load_ar_association(project, :project_groups).
        select { |g| g.data_source_id == object.data_source_id }.
        filter_map(&:slug)
    end

    def project_funders
      return [] unless project.present?

      funders = load_ar_association(project, :funders)
      funders.to_a.select { |f| f.active_on?(active_date) }
    end
  end
end
