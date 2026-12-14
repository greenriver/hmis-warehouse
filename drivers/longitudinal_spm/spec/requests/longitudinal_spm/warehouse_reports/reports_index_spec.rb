###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'LongitudinalSpm::WarehouseReports::Reports index', type: :request do
  include_context 'report visibility users'

  let(:report_class) { LongitudinalSpm::Report }
  let(:report_definition_url) { 'longitudinal_spm/warehouse_reports/reports' }
  let(:previous_project_type_codes) { ['es_entry_exit'] }
  # Defined after the shared context so it overrides the context's empty default.
  let(:report_attributes) { { options: { project_type_codes: previous_project_type_codes } } }

  def index_filter
    controller.instance_variable_get(:@filter)
  end

  context 'with a user who has no previous report' do
    let(:user_without_report) { user_with_role(can_view_assigned_reports: true, can_view_clients: true) }

    before { sign_in(user_without_report) }

    it 'renders the index with the default SPM project types' do
      get longitudinal_spm_warehouse_reports_reports_path

      expect(response).to have_http_status(:ok)
      default_codes = report_class.default_project_type_codes.map(&:to_s)
      expect(index_filter.project_type_codes.map(&:to_s)).to match_array(default_codes)
    end
  end

  context 'with a user who has a previous report' do
    before { sign_in(own_reports_user) }

    it 'renders the index with the previous report project types' do
      get longitudinal_spm_warehouse_reports_reports_path

      expect(response).to have_http_status(:ok)
      expect(index_filter.project_type_codes.map(&:to_s)).to match_array(previous_project_type_codes)
    end
  end
end
