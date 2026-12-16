###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module PerformanceMeasurement
  # Bed details are stored as [{ warehouse project id => days }]. Project names depend on what the user may see.
  class BedDetailRows
    def initialize(user:)
      @user = user
      @project_names = {}
    end

    # Looks up the projects of many cells at once, so #rows doesn't query for each cell.
    def preload(cells)
      load_project_names(cells.compact.flat_map { |details| project_ids(details) })
    end

    def rows(details)
      load_project_names(project_ids(details))
      details.flat_map(&:to_a).map do |project_id, days|
        { 'project' => @project_names[project_id.to_i], 'days' => ActiveSupport::NumberHelper.number_to_delimited(days) }
      end
    end

    private def project_ids(details)
      details.flat_map(&:keys).map(&:to_i)
    end

    # A project the user can't report on, or one that no longer exists, shows the confidential name.
    # Confidential projects stay in scope so Project#name can apply the user's confidential-name access.
    private def load_project_names(ids)
      missing_ids = ids.uniq - @project_names.keys
      return if missing_ids.empty?

      @user.policy_context.preload_project_dependencies(missing_ids)
      projects = GrdaWarehouse::Hud::Project.
        viewable_by(@user, confidential_scope_limiter: :all, permission: :can_view_assigned_reports).
        where(id: missing_ids).
        index_by(&:id)
      missing_ids.each do |id|
        @project_names[id] = projects[id]&.name(@user) || GrdaWarehouse::Hud::Project.confidential_project_name
      end
    end
  end
end
