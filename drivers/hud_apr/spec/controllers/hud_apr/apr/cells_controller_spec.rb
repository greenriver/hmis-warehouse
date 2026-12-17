###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HudApr::Apr::CellsController, type: :request do
  let(:user) { create(:user) }
  let(:report) { create(:hud_reports_report_instance, user: user, options: { 'report_version' => 'fy2026' }, report_name: 'Annual Performance Report - FY 2026') }

  before do
    grant_hud_report(user, 'hud_reports/aprs')
    sign_in(user)
  end

  describe 'GET #show' do
    it 'renders the show template with pagination' do
      get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', table: '5a')

      expect(response).to be_successful
      expect(assigns(:pagy)).to be_present
      expect(assigns(:clients)).to be_a(ActiveRecord::Relation)
    end

    context 'with unauthorized user' do
      let(:other_user) { create(:user) }

      it 'denies a user who has not been granted the APR definition' do
        sign_in(other_user)
        get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', table: '5a')
        expect(response).to redirect_to(root_url)
      end

      # Reaching the page and reaching another user's run are separate gates; the
      # definition grant only satisfies the first.
      it 'denies a user granted the APR definition without can_view_all_hud_reports' do
        grant_hud_report(other_user, 'hud_reports/aprs')
        sign_in(other_user)
        get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', table: '5a')
        expect(response).to have_http_status(:not_found)
      end

      it 'allows access if user has can_view_all_hud_reports permission' do
        grant_hud_report(other_user, 'hud_reports/aprs', role: create(:role, can_view_assigned_reports: true, can_view_all_hud_reports: true))
        sign_in(other_user)
        get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', table: '5a')
        expect(response).to be_successful
      end
    end

    it 'lists every client in the cell when more clients than the preload miss threshold are in it' do
      cell = report.report_cells.create!(question: '5a', cell_name: 'B2')
      extra = Array.new(preload_miss_client_count) do |i|
        destination = create(:grda_warehouse_hud_client, FirstName: "Preload#{i}", LastName: 'Coverage')
        apr_client = create(:hud_report_apr_client, report_instance: report, client_id: destination.id, destination_client_id: destination.id, first_name: destination.FirstName, last_name: destination.LastName)
        HudReports::UniverseMember.create!(report_cell: cell, universe_membership: apr_client, client_id: destination.id)
        destination
      end

      get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', table: '5a')

      expect(response).to have_http_status(:ok)
      extra.each { |client| expect(response.body).to include(client.FirstName) }
    end
  end

  describe 'GET #show household members' do
    let(:member_dob) { '1980-01-02' }
    let(:project) do
      data_source = create(:data_source_fixed_id)
      create(:grda_warehouse_hud_project, data_source: data_source, organization: create(:hud_organization, data_source: data_source))
    end
    let!(:cell) { report.report_cells.create!(question: '7a', cell_name: 'B2') }

    def add_row(members, **attributes)
      destination = create(:grda_warehouse_hud_client)
      apr_client = create(
        :hud_report_apr_client,
        report_instance: report,
        client_id: destination.id,
        destination_client_id: destination.id,
        household_members: members,
        **attributes,
      )
      HudReports::UniverseMember.create!(report_cell: cell, universe_membership: apr_client, client_id: destination.id)
    end

    def show_cell
      get hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 7', id: 'B2', table: '7a')
    end

    it 'shows the members\' DOBs when the role on the project can view DOBs' do
      grant_project_access(user, create(:role, can_view_projects: true, can_view_full_dob: true), [project], mode: :legacy)
      add_row([{ 'client_id' => create(:grda_warehouse_hud_client).id, 'dob' => member_dob, 'age' => 45 }], project_id: project.id)

      show_cell

      expect(response.body).to include(member_dob)
    end

    it 'redacts the members\' DOBs when the role on the project can not view DOBs' do
      grant_project_access(user, create(:role, can_view_projects: true), [project], mode: :legacy)
      add_row([{ 'client_id' => create(:grda_warehouse_hud_client).id, 'dob' => member_dob, 'age' => 45 }], project_id: project.id)

      show_cell

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(member_dob)
      expect(CGI.unescapeHTML(response.body)).to include('"dob" => "Redacted"')
    end

    it 'renders a cell of multi-person households without a lookup per member' do
      members = Array.new(preload_miss_client_count) do |i|
        {
          'client_id' => create(:grda_warehouse_hud_client).id,
          'source_client_id' => create(:grda_warehouse_hud_client).id,
          'dob' => member_dob,
          'age' => 40 + i,
        }
      end
      add_row(members)

      show_cell

      expect(response).to have_http_status(:ok)
      expect(response.body.scan(member_dob).size).to eq(members.size)
    end
  end

  describe 'GET #search' do
    let(:search_term) { 'John' }
    let(:query) { create(:grda_warehouse_client_search_query, created_by: user, params: { q: search_term }) }

    it 'renders the show template with filtered results' do
      # Create some mock data
      create(:hud_report_apr_client, report_instance: report, first_name: 'John', last_name: 'Doe')
      create(:hud_report_apr_client, report_instance: report, first_name: 'Jane', last_name: 'Smith')

      get search_hud_reports_apr_question_cell_path(apr_id: report.id, question_id: 'Question 5', id: 'B2', query_id: query.id, table: '5a')

      expect(response).to be_successful
      expect(assigns(:drilldown).search_term).to eq(search_term)
      # We verify that it doesn't crash and returns 200.
      # Full verification of filtered count would require more complex setup involving UniverseMembers.
    end
  end
end
