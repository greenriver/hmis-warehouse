###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Base class for a report type's clients.
module HudReports
  class ReportClientBase < GrdaWarehouseBase
    self.abstract_class = true

    has_many :report_clients, as: :universe_membership, dependent: :destroy

    def display_value(col, pii_policy:, include_content_tag: true, cell_val: nil, calculate_cell: true)
      cell_val = structured_value(col.to_s, fetch_cell_value(col)) if calculate_cell

      return format_complex_value(col, cell_val, pii_policy, include_content_tag) if cell_val.is_a?(Array) || cell_val.is_a?(Hash)
      return format_boolean(cell_val, include_content_tag) if cell_val.in?([true, false])

      transform_value(col.to_s, cell_val, pii_policy)
    end

    def destination_client_id_for_pii
      return destination_client_id if self.class.column_names.include?('destination_client_id')
      return client_id if self.class.column_names.include?('client_id')

      nil
    end

    def self.search_clients(scope, search_term, viewer: nil)
      return scope if search_term.blank?
      return scope unless searchable?

      scope = apply_search_scope(scope)
      columns = search_columns
      return scope if columns.empty?

      sanitized_term = sanitize_sql_like(search_term).downcase
      not_restricted = restricted_condition(viewer: viewer)

      conditions = columns.map do |col|
        condition = Arel::Nodes::NamedFunction.new('LOWER', [col]).matches("%#{sanitized_term}%")
        condition = condition.and(not_restricted) if not_restricted && pii_search_columns.include?(col)
        condition
      end

      scope.where(conditions.inject(:or)).distinct
    end

    # A hidden client (HMIS-restricted or retention-inactive) must not be discoverable via
    # name/SSN matches (see app/models/concerns/client_search.rb), even though exact-ID matches
    # remain allowed. With +viewer+, restricted clients that viewer can view stay discoverable.
    def self.restricted_condition(viewer: nil)
      return nil if pii_search_columns.empty? || restricted_client_id_columns.empty?

      restricted_client_id_columns.map { |col| GrdaWarehouse::HiddenClients.not_hidden(col, viewer: viewer) }.inject(:and)
    end

    def self.searchable?
      search_columns.any?
    end

    def self.apply_search_scope(scope)
      scope
    end

    def self.search_columns
      []
    end

    def self.pii_search_columns
      []
    end

    # Subclasses describe how the columns of a structured value display; unlabeled keys are humanized.
    def self.structured_value_spec(_col)
      StructuredData::ColumnSpec::NONE
    end

    def self.restricted_client_id_columns
      []
    end

    private

    # Subclasses reshape a stored value here, e.g. into rows that read as a table.
    def structured_value(_col, value)
      value
    end

    def fetch_cell_value(col)
      # We are expecting some columns to come through with a dot notation.
      # This will separate the object and method in order to call the appropriate column/method
      # while similarly allowing the method to be called if the column is not passed using dot notation.
      col.to_s.split('.').inject(self) do |obj, method|
        return nil unless obj

        if obj.respond_to?(:column_names) && obj.class.column_names.include?(method)
          obj[method]
        else
          obj.send(method)
        end
      end
    end

    def format_complex_value(col, value, pii_policy, include_content_tag)
      if value.is_a?(Array)
        # For Arrays, calculate each array element's value using the column name for the array
        value = value.map { |item| display_value(col, pii_policy: pii_policy, include_content_tag: false, cell_val: item, calculate_cell: false) }
      elsif value.is_a?(Hash)
        # For Hashes, calculate each entry's value using each entry's key as the column name
        value.each do |k, v|
          value[k] = display_value(k.to_s, pii_policy: pii_policy, include_content_tag: false, cell_val: v, calculate_cell: false)
        end
      end

      return StructuredData::HtmlTable.render(value, spec: self.class.structured_value_spec(col.to_s)) if include_content_tag

      value
    end

    def format_boolean(value, include_content_tag)
      Reports::ModelApplicationHelper.new.yes_no(value, include_content_tag: include_content_tag)
    end

    def transform_value(column, value, pii_policy)
      case column
      when /project_type$/
        HudHelper.util.project_type_brief(value)
      when /prior_living_situation$/
        HudHelper.util.living_situation(value)
      when /.*destination$/
        HudHelper.util.destination(value)
      when /_days_/
        number_with_delimiter(value)
      when /.*length_of_stay$/
        HudHelper.util.residence_prior_length_of_stay(value)
      when /^ssn$/
        GrdaWarehouse::PiiProvider.viewable_ssn(value, policy: pii_policy)
      when /^dob$/
        GrdaWarehouse::PiiProvider.viewable_dob(value, policy: pii_policy)
      when /ssn_quality$/
        HudHelper.util.ssn_data_quality(value)
      when /name_quality$/
        HudHelper.util.name_data_quality(value)
      when /dob_quality$/
        HudHelper.util.dob_data_quality(value)
      when /veteran_status$/
        HudHelper.util.veteran_status(value)
      when /relationship_to_hoh$/
        HudHelper.util.relationship_to_hoh(value)
      when /.*disabling_condition$/
        HudHelper.util.disability_response(value)
      when /.*first_name$/, /.*last_name$/, /.*middle_name$/, /.*full_name$/, /.*brief_name$/
        GrdaWarehouse::PiiProvider.viewable_name(value, policy: pii_policy)
      when /.*hiv_aids/
        GrdaWarehouse::PiiProvider.viewable_hiv_status(value, policy: pii_policy)
      else
        value
      end
    end
  end
end
