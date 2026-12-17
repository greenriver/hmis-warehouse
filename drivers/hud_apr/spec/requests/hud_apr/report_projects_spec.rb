###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'APR report projects', type: :request do
  include HudReportAccess

  let!(:data_source) { create :data_source_fixed_id }
  let!(:organization) { create :grda_warehouse_hud_organization }
  let!(:project) { create :grda_warehouse_hud_project, ProjectType: 3, OrganizationID: organization.OrganizationID }
  let!(:other_project) { create :grda_warehouse_hud_project, ProjectType: 3, OrganizationID: organization.OrganizationID }
  let(:user) { create :acl_user }
  let(:filter_options) { { start: '2025-10-01', end: '2026-09-30', coc_codes: ['MA-500'] } }

  before do
    GrdaWarehouse::Lookups::CocCode.maintain!
    [project, other_project].each do |p|
      create :hud_project_coc, project: p, ProjectID: p.ProjectID, data_source_id: p.data_source_id, coc_code: 'MA-500'
    end
    collection = create :collection
    collection.set_viewables({ projects: [project.id] })
    setup_access_control(user, create(:role, can_view_assigned_reports: true), collection)
    grant_hud_report(user, 'hud_reports/aprs')
    sign_in(user)
  end

  def created_project_ids
    HudReports::ReportInstance.order(:id).last.project_ids
  end

  describe 'creating a report' do
    it 'reports on the selected project' do
      post hud_reports_aprs_path, params: { filter: filter_options.merge(project_ids: [project.id]) }

      expect(created_project_ids).to eq([project.id])
    end

    it 'reports on no projects when the selected project is excluded' do
      post hud_reports_aprs_path, params: { filter: filter_options.merge(project_ids: [project.id], excluded_project_ids: [project.id]) }

      expect(created_project_ids).to eq([0])
    end

    it 'reports on no projects when the selected project is not viewable' do
      post hud_reports_aprs_path, params: { filter: filter_options.merge(project_ids: [other_project.id]) }

      expect(created_project_ids).to eq([0])
    end
  end

  describe 'creating a report for one question' do
    it 'reports on the selected project' do
      post hud_reports_apr_questions_path(0), params: { question: 'Question 7', filter: filter_options.merge(project_ids: [project.id]) }

      expect(created_project_ids).to eq([project.id])
    end

    it 'reports on no projects when the selected project is excluded' do
      post hud_reports_apr_questions_path(0), params: {
        question: 'Question 7',
        filter: filter_options.merge(project_ids: [project.id], excluded_project_ids: [project.id]),
      }

      expect(created_project_ids).to eq([0])
    end
  end
end
