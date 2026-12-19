###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool::DqConcern
  extend ActiveSupport::Concern
  included do
    def self.import_intermediate!(values)
      import!(
        values,
        batch_size: 5_000,
        on_duplicate_key_update: {
          conflict_target: [:id],
          columns: attribute_names.map(&:to_sym),
        },
      )
    end

    # How the columns of a structured (hash or array) value display, keyed by detail header.
    def self.structured_value_spec(_key)
      StructuredData::ColumnSpec::NONE
    end

    def self.section_title(slug, report)
      sections(report)[slug].try(:[], :title)
    end

    def self.section_description(slug, report)
      sections(report)[slug].try(:[], :description)
    end

    def self.required_for(slug, report)
      sections(report)[slug].try(:[], :required_for)
    end

    def self.calculate_issues(report_items, report)
      calculate(report_items: report_items, report: report)
    end

    def self.detail_headers_for(slug, report, export:)
      section = sections(report)[slug.to_sym]

      header_source = if export
        detail_headers_for_export
      else
        detail_headers
      end
      headers = header_source.transform_values { |v| v.except(:translator) }
      return headers unless section

      columns = section[:detail_columns]
      return headers unless columns.present?

      headers.select { |k, _| k.in?(columns) }
    end

    def transform_value(key, value, pii_policy)
      case key
      when /.*first_name$/, /.*last_name$/, /.*middle_name$/, /.*full_name$/, /.*brief_name$/
        GrdaWarehouse::PiiProvider.viewable_name(value, policy: pii_policy)
      when /^dob$/
        GrdaWarehouse::PiiProvider.viewable_dob(value, policy: pii_policy)
      when /^ssn$/, /^ssn_issue_reason$/
        GrdaWarehouse::PiiProvider.viewable_ssn(value, policy: pii_policy)
      when /.*hiv_aids/
        GrdaWarehouse::PiiProvider.viewable_hiv_status(value, policy: pii_policy)
      else
        value
      end
    end

    def download_value(key, pii_policy:, overlap_lookup: nil, project_names: nil)
      translator = self.class.detail_headers[key][:translator]
      value = transform_value(key, public_send(key), pii_policy)
      value = resolve_project_name(project_names) if key.to_sym == :project_name
      value = resolve_overlap_details(key, value, overlap_lookup)
      return translator.call(value) if translator.present?
      return value == true ? 'Yes' : 'No' if value.in?([true, false])

      value
    end

    # The stored project_name reflects the access of the user who ran the report, so it is never displayed.
    def resolve_project_name(project_names)
      (project_names || {}).fetch(project_id, HmisDataQualityTool::Client::REDACTED_PROJECT_NAME)
    end

    # Item classes whose details reference projects outside the report redefine this
    def resolve_overlap_details(_key, value, _lookup)
      value
    end

    def overlaps_outside_report?(_columns)
      false
    end

    # Returns the project_id to use for PII policy checks
    # For items with multiple projects (like Client), finds the first one the user has access to
    # Falls back to the first project_id if none are accessible
    def project_id_for_policy(viewable_project_ids:)
      if respond_to?(:project_ids) && project_ids.present?
        (project_ids & viewable_project_ids)&.first || project_ids.first
      else
        project_id
      end
    end

    # returns [stay_length_category, stay_length_limit]
    def self.stay_length_limit(key, report)
      section = sections(report)[key]
      # To maintain compatibility with the API
      values = [nil, nil]
      return values unless section.present?

      limits = HmisDataQualityTool::Goal.stay_length_categories.map do |stay_length_category|
        [stay_length_category, section[stay_length_category]] if section[stay_length_category].present?
      end.compact
      return values unless limits.present?

      limits.first
    end
  end
end
