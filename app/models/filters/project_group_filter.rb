###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Filters
  # The selections saved in a project group's options. CoC choices have their own keys because
  # `HudFilterBase` uses `coc_codes` to narrow a selection, and a group's choices add together.
  class ProjectGroupFilter < HudFilterBase
    attribute :included_coc_codes, Array, default: [].freeze
    attribute :excluded_coc_codes, Array, default: [].freeze

    # The user the selections are described to. Without one, confidential names are masked.
    # `user` can't stand in: a saved group's filter runs as the system user.
    attr_accessor :viewer

    def update(filters)
      super
      return self unless filters.present?

      filters = filters.to_h.with_indifferent_access
      self.included_coc_codes = normalize_input_array(filters[:included_coc_codes], &:to_s) || included_coc_codes
      self.excluded_coc_codes = normalize_input_array(filters[:excluded_coc_codes], &:to_s) || excluded_coc_codes
      self
    end

    # `describe_filter` lists selections in this order
    def for_params
      filters = super[:filters].flat_map do |key, value|
        next [[key, value]] unless key == :project_ids

        [[key, value], [:included_coc_codes, included_coc_codes]]
      end.to_h
      { filters: filters.merge(excluded_coc_codes: excluded_coc_codes) }
    end

    def known_params
      super + [{ included_coc_codes: [], excluded_coc_codes: [] }]
    end

    def describe(key, value = chosen(key), labels: {})
      title = case key
      when :included_coc_codes
        'CoC Codes'
      when :excluded_coc_codes
        'Excluded CoC Codes'
      else
        return super
      end

      [title, value] if value.present?
    end

    # Only the projects picked by name that are in the group. Reports list every effective project
    # instead, because their other selections narrow the picks; a group's add to them.
    def chosen_projects
      project_names_for_viewer(effective_project_ids & project_ids) if project_ids.present?
    end

    def chosen_excluded_projects
      project_names_for_viewer(excluded_project_ids) if excluded_project_ids.compact_blank.present?
    end

    def chosen_organizations
      return unless organization_ids.present?

      GrdaWarehouse::Hud::Organization.where(id: organization_ids).map { |organization| organization.name(viewer) }
    end

    # A group can cover thousands of projects, so only the ones that may need masking are checked
    # against the viewer's permissions
    private def project_names_for_viewer(ids)
      projects = GrdaWarehouse::Hud::Project.where(id: ids)
      non_confidential = projects.non_confidential
      other_projects = projects.where.not(id: non_confidential.select(:id)).to_a
      viewer&.policy_context&.preload_project_dependencies(other_projects.map(&:id)) if other_projects.any?

      non_confidential.pluck(:ProjectName) + other_projects.map { |project| project.name(viewer) }
    end
  end
end
