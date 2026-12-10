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

    def rows(details)
      details.flat_map(&:to_a).map do |project_id, days|
        { 'project' => project_name(project_id), 'days' => ActiveSupport::NumberHelper.number_to_delimited(days) }
      end
    end

    # A project the user can't see the name of, or one that no longer exists, shows the confidential name
    private def project_name(project_id)
      @project_names[project_id.to_s] ||= GrdaWarehouse::Hud::Project.find_by(id: project_id)&.name(@user) ||
        GrdaWarehouse::Hud::Project.confidential_project_name
    end
  end
end
