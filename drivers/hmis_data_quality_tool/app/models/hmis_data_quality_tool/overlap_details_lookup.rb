###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool
  # What the viewing user may see of each overlap entry, built by Report#overlap_details_lookup.
  # - project_names: {project_id => name}, already redacted where the user may not see the project
  # - real_name_project_ids: projects whose enrollment identifiers the user may see
  # - identifiers: {enrollment id => {personal_id:, hmis_enrollment_id:, data_source:}}
  OverlapDetailsLookup = Data.define(:project_names, :real_name_project_ids, :identifiers) do
    def project_name(project_id)
      project_names.fetch(project_id, Client::REDACTED_PROJECT_NAME)
    end

    # Identifiers follow the project name's redaction, but stay visible when the name is only masked
    # as confidential. Redaction fails closed: an entry outside the report with no project_id is
    # redacted. Entries in the report without a project_id were stored with a name and keep their identifiers.
    def identifiers_visible?(project_id, outside:)
      project_id ? real_name_project_ids.include?(project_id) : !outside
    end

    def identifiers_for(enrollment_id, project_id:, outside:)
      visible = identifiers_visible?(project_id, outside: outside)
      found = identifiers.fetch(enrollment_id, {})
      {
        'personal_id' => visible ? found[:personal_id] : Client::REDACTED_IDENTIFIER,
        'hmis_enrollment_id' => visible ? found[:hmis_enrollment_id] : Client::REDACTED_IDENTIFIER,
        'data_source' => visible ? found[:data_source] : Client::REDACTED_IDENTIFIER,
      }
    end
  end

  OverlapDetailsLookup::NONE = OverlapDetailsLookup.new(project_names: {}, real_name_project_ids: Set.new, identifiers: {})
end
