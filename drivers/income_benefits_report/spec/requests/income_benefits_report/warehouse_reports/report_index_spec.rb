###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'IncomeBenefitsReport::WarehouseReports::Report index', type: :request do
  include_context 'report visibility users'

  let(:report_class) { IncomeBenefitsReport::Report }
  let(:report_definition_url) { 'income_benefits_report/warehouse_reports/report' }
  let(:previous_project_type_codes) { ['es_entry_exit'] }
  # Defined after the shared context so it overrides the context's empty default.
  let(:report_attributes) do
    {
      report_date_range: '2024-01-01..2024-01-31',
      comparison_date_range: '2023-01-01..2023-01-31',
      options: { 'filters' => { 'project_type_codes' => previous_project_type_codes } },
    }
  end

  def index_filter
    controller.instance_variable_get(:@filter)
  end

  context 'with a user who has no previous report' do
    let(:user_without_report) { user_with_role(can_view_assigned_reports: true, can_view_clients: true) }

    before { sign_in(user_without_report) }

    it 'renders the index with the default project types' do
      get income_benefits_report_warehouse_reports_report_index_path

      expect(response).to have_http_status(:ok)
      default_codes = report_class.new.default_project_types.map(&:to_s)
      expect(index_filter.project_type_codes.map(&:to_s)).to match_array(default_codes)
    end
  end

  context 'with a user who has a previous report' do
    before { sign_in(own_reports_user) }

    it 'renders the index with the previous report project types' do
      get income_benefits_report_warehouse_reports_report_index_path

      expect(response).to have_http_status(:ok)
      expect(index_filter.project_type_codes.map(&:to_s)).to match_array(previous_project_type_codes)
    end
  end
end
