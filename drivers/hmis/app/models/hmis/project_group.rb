###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Hmis
  # Criteria-based grouping of HMIS projects.
  #
  # Membership criteria is stored as JSON on the group. The current project list
  # is materialized in the hmis_project_project_groups join table, which lists
  # every project that currently belongs to each group. Call
  # maintain_project_lists! to refresh those join rows after criteria changes.
  #
  # Current uses:
  # - Access controls, where project groups can determine which projects a user
  #   can view or administer (via Collections)
  # - Workspaces, where project groups back high-level UI context switchers
  #   without changing access permissions
  # - CE eligibility scope, where a single project group can
  #   limit which enrollments contribute to enrollment-scoped CE match fields
  #   (via hmis_ce/eligibility_project_group_id)
  # - Form rules, where a rule can target a group to apply a form to its projects
  #   (via Hmis::Form::Instance)
  # - Form item rules, where a `projectGroups` rule shows or hides an item based
  #   on whether the project is in the group with the given slug
  #
  # Likely future uses include reporting segmentation.
  #
  # See issue #9097 for broader product context and open questions around using
  # project groups as a general HMIS grouping primitive.
  class ProjectGroup < GrdaWarehouseBase
    self.table_name = 'hmis_project_groups'
    acts_as_paranoid
    has_paper_trail
    include ::Hmis::Concerns::HmisArelHelper

    SLUG_FORMAT = /\A[a-z0-9]+(?:[-_][a-z0-9]+)*\z/

    normalizes :slug, with: ->(slug) { slug.strip.downcase.presence }

    validate :data_source_must_be_hmis
    validates :name, uniqueness: { scope: :data_source_id, conditions: -> { where(deleted_at: nil) } }
    validates :slug,
              format: { with: SLUG_FORMAT },
              length: { maximum: 100 },
              uniqueness: { scope: :data_source_id, conditions: -> { where(deleted_at: nil) } },
              allow_nil: true
    validate :slug_unchanged_while_referenced, if: -> { will_save_change_to_slug? && slug_in_database.present? }
    before_destroy :prevent_destroy_if_used_for_ce_eligibility
    before_destroy :prevent_destroy_if_used_by_active_form_rules
    before_destroy :prevent_destroy_if_referenced_by_forms

    belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource'
    has_and_belongs_to_many :projects, class_name: 'Hmis::Hud::Project', join_table: :hmis_project_project_groups, foreign_key: :hmis_project_group_id
    has_and_belongs_to_many :warehouse_projects, class_name: 'GrdaWarehouse::Hud::Project', join_table: :hmis_project_project_groups, foreign_key: :hmis_project_group_id
    has_many :workspaces, class_name: 'Hmis::Workspace', dependent: :restrict_with_error, foreign_key: :hmis_project_group_id

    def active_form_rules
      Hmis::Form::Instance.active.for_project_groups.where(entity_id: id)
    end

    # GroupViewableEntities that are associated with this project group
    has_many :hmis_group_viewable_entities, -> { where(entity_type: 'Hmis::ProjectGroup') }, class_name: 'Hmis::GroupViewableEntity', foreign_key: :entity_id

    scope :viewable_by, ->(user) do
      # Only HMIS admins. We may expand visibility of project groups later with new permissions.
      return all if HmisEnforcement.hmis_admin_visible?(user)

      none
    end

    scope :editable_by, ->(user) do
      # Only HMIS admins. We may expand visibility of project groups later with new permissions.
      return all if HmisEnforcement.hmis_admin_visible?(user)

      none
    end

    # Search for project groups by group name or project name
    scope :text_search, ->(text) do
      query = text.gsub(/[^0-9a-zA-Z ]/, '')
      return none unless query.present?

      distinct.left_outer_joins(:projects).
        where(
          arel_table[:name].lower.matches("%#{query.downcase}%").
          or(p_t[:ProjectName].lower.matches("%#{query.downcase}%")),
        )
    end

    def any_inclusion_criteria?
      JSON.parse(inclusion_criteria || '{}').compact_blank.any?
    end

    def any_exclusion_criteria?
      JSON.parse(exclusion_criteria || '{}').compact_blank.any?
    end

    # True when this group is the deployment-wide CE eligibility project group.
    def used_for_ce_eligibility?
      Hmis::Ce.configuration.eligibility_project_group_id == id
    rescue Hmis::Ce::Configuration::Misconfiguration
      false
    end

    def parsed_inclusion_criteria= criteria
      self.inclusion_criteria = criteria.to_json
    end

    def parsed_inclusion_criteria
      @parsed_inclusion_criteria ||= Hmis::ProjectGroupCriteria.new(inclusion_criteria, data_source_id: data_source_id)
    end

    def parsed_exclusion_criteria= criteria
      self.exclusion_criteria = criteria.to_json
    end

    def parsed_exclusion_criteria
      @parsed_exclusion_criteria ||= Hmis::ProjectGroupCriteria.new(exclusion_criteria, data_source_id: data_source_id)
    end

    def self.project_ids_for(id)
      find_by(id: id)&.projects&.pluck(:id) || []
    end

    def self.slugs_for(project, data_source_id: project.data_source_id)
      project.project_groups.
        where(data_source_id: data_source_id).
        where.not(slug: nil).
        order(:slug).
        pluck(:slug)
    end

    def self.maintain_project_lists!
      find_each(&:maintain_projects!)
    end

    def maintain_projects!
      # this directly updates the hmis_project_project_groups join table
      self.projects = Hmis::Hud::Project.hmis.where(data_source_id: data_source_id).where(id: effective_project_ids)
    end

    def effective_project_ids
      included_project_ids = parsed_inclusion_criteria.effective_project_ids
      excluded_project_ids = parsed_exclusion_criteria.effective_project_ids
      included_project_ids - excluded_project_ids
    end

    def markdown_notes
      SafeUserMarkdown.render(notes, strip_html: true)
    end

    # Custom validation to ensure the data source is an HMIS data source
    def data_source_must_be_hmis
      return if data_source&.hmis?

      errors.add(:data_source, 'must be an HMIS data source')
    end

    def prevent_destroy_if_used_for_ce_eligibility
      return unless used_for_ce_eligibility?

      errors.add(:base, 'Cannot delete project group configured as the CE eligibility project group')
      throw(:abort)
    end

    def prevent_destroy_if_used_by_active_form_rules
      return unless active_form_rules.exists?

      errors.add(:base, 'Cannot delete project group used by an active form rule')
      throw(:abort)
    end

    # Draft and published form definitions in this data source whose rules reference the slug.
    # Retired versions are excluded on purpose, so a slug can change once no draft or published
    # version uses it. Records collected on a retired version still render with it; after such a
    # change their INCLUDE items hide and the filter reports the missing slug to Sentry.
    def referencing_form_definitions(slug_value = slug_in_database)
      return [] if slug_value.blank?

      Hmis::Form::Definition.
        in_data_source(data_source_id).
        where(status: [Hmis::Form::Definition::DRAFT, Hmis::Form::Definition::PUBLISHED]).
        where('definition::text LIKE ?', '%"projectGroups"%').
        select { |definition| Hmis::Form::ProjectGroupRuleReferences.call(definition.definition).key?(slug_value) }
    end

    def slug_unchanged_while_referenced
      referencing = referencing_form_definitions
      return if referencing.empty?

      errors.add(:slug, "cannot be changed while used by form rules: #{referencing.map(&:identifier).uniq.join(', ')}")
    end

    def prevent_destroy_if_referenced_by_forms
      referencing = referencing_form_definitions
      return if referencing.empty?

      errors.add(:base, "Cannot delete project group used by form rules: #{referencing.map(&:identifier).uniq.join(', ')}")
      throw(:abort)
    end

    ##
    # Marks this entity as deleted in all group viewable records.
    #
    # This prevents the entity from being viewed as part of any group.
    #
    # @return [void]
    def remove_from_group_viewable_entities!
      Hmis::GroupViewableEntity.where(
        entity_type: self.class.sti_name,
        entity_id: id,
      ).update_all(deleted_at: Time.current)
    end
  end
end
