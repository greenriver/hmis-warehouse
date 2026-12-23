###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Filters
  # Resolves a project group's saved options into its project list, against every project
  # rather than the ones a user can see.
  #
  # `ProjectGroupsController` saves only the projects, organizations, and data sources the editor
  # can see, and only CoC codes with a project the editor can see, plus saved exclusions the
  # editor can't see. Included project types and CoC codes cover every matching non-confidential
  # project. Selections made outside that form, such as by `ProjectGroup.import_csv`, aren't
  # limited. Build it only through `for_project_group`, so it is never given request params or any
  # options other than a saved group's.
  #
  # Confidential projects are kept when picked by name, and left out of organization, data
  # source, project type, and CoC selections, as the project group form tells editors.
  class SystemProjectHudFilter < ProjectGroupFilter
    private_class_method :new

    def self.for_project_group(project_group)
      filter = new(user_id: User.setup_system_user.id).update(project_group.options)
      filter.coc_codes = []
      filter
    end

    def all_project_scope
      GrdaWarehouse::Hud::Project.non_confidential
    end

    def criteria_project_scope
      GrdaWarehouse::Hud::Project.all
    end

    def effective_project_ids
      # super returns [0] when nothing matches
      ids = (super - [0]) | project_ids_in_included_cocs
      reject_excluded_project_ids(ids).presence || [0]
    end

    def reject_excluded_project_ids(project_ids)
      super - project_ids_in_excluded_cocs
    end

    def effective_project_ids_from_projects
      @effective_project_ids_from_projects ||= begin
        submitted_ids = project_ids.map(&:to_i)
        submitted_ids.empty? ? [] : GrdaWarehouse::Hud::Project.where(id: submitted_ids).pluck(:id)
      end
    end

    private def project_ids_in_included_cocs
      project_ids_in_cocs(all_project_scope, included_coc_codes)
    end

    # Unlike inclusions, exclusions cover confidential projects, which can be picked by name
    private def project_ids_in_excluded_cocs
      project_ids_in_cocs(GrdaWarehouse::Hud::Project.all, excluded_coc_codes)
    end

    private def project_ids_in_cocs(scope, coc_codes)
      return [] if coc_codes.empty?

      scope.in_coc(coc_code: coc_codes).distinct.pluck(p_t[:id])
    end

    # A new project group isn't visible to the system user until system group maintenance runs
    private def viewable_project_group_scope
      GrdaWarehouse::ProjectGroup.all
    end
  end
end
