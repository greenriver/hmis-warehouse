###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The Outcomes pages drop selected projects the user can't report on. A selection
# that resolves to nothing must report no projects, not every reportable one.
RSpec.describe WarehouseReport::Outcomes::RrhReport, type: :model do
  include AccessControlSetup

  let(:user) { create(:acl_user) }
  let(:data_source) { create(:source_data_source) }
  # Non-confidential scoping joins the organization, so the projects need one
  let(:organization) { create(:hud_organization, data_source: data_source) }
  let(:rrh_type) { HudHelper.util.project_type_number_from_code(:rrh).first }
  let!(:reportable_project) do
    create(:hud_project, data_source: data_source, OrganizationID: organization.OrganizationID, ProjectType: rrh_type)
  end
  let!(:hidden_project) do
    create(:hud_project, data_source: data_source, OrganizationID: organization.OrganizationID, ProjectType: rrh_type)
  end

  before do
    collection = create(:collection)
    collection.set_viewables(projects: [reportable_project.id])
    setup_access_control(user, create(:role, can_view_assigned_reports: true), collection)
  end

  def report_for(project_ids)
    filter = WarehouseReport::Outcomes::OutcomesFilter.new(user_id: user.id, project_ids: project_ids)
    filter.project_type_numbers = [rrh_type]
    described_class.new(filter)
  end

  it 'reports no projects when every selected project is hidden' do
    report = report_for([hidden_project.id])

    expect(report.all_projects).to be false
    expect(report.projects).to be_empty
  end

  it 'reports the selected project when it is reportable' do
    report = report_for([reportable_project.id])

    expect(report.all_projects).to be false
    expect(report.projects.pluck(:id)).to eq([reportable_project.id])
  end

  it 'reports all reportable projects when nothing is selected' do
    expect(report_for([]).all_projects).to be true
  end

  describe '#returns_to_shelter' do
    let(:exit_date) { Date.new(2024, 3, 15) }
    let(:report) { report_for([reportable_project.id]) }

    def housed(client_id)
      Reporting::Housed.create!(client_id: client_id, housing_exit: exit_date, destination: 1)
    end

    def return_entry(client_id, date)
      Reporting::Return.create!(
        client_id: client_id,
        first_date_in_program: date,
        service_history_enrollment_id: client_id * 100 + date.yday,
        record_type: 'entry',
        race: 'White',
        gender: 1,
      )
    end

    let!(:returner) { housed(101) }
    let!(:early_returner) { housed(102) }

    before do
      return_entry(101, exit_date + 90.days)
      return_entry(101, exit_date + 20.days)
      return_entry(101, exit_date)
      return_entry(101, exit_date - 10.days)
      return_entry(102, exit_date - 5.days)
      return_entry(103, exit_date + 1.day)
    end

    it 'uses the first entry strictly after the exit and ignores clients outside the leaver scope' do
      result = report.returns_to_shelter(Reporting::Housed.where(id: [returner.id, early_returner.id]))

      expect(result.keys).to contain_exactly(101)
      expect(result[101]).to include(
        entry_date: exit_date + 20.days,
        exit_date: exit_date,
        days_to_return: 20,
      )
    end

    it 'computes the percent of leavers who returned' do
      allow(report).to receive(:ph_leavers).and_return(Reporting::Housed.where(id: [returner.id, early_returner.id]))

      expect(report.percent_returns_to_shelter_after_ph_exit).to eq(50.0)
    end

    it 'reads warehouse_returns only for the leavers' do
      sql = []
      callback = ->(*, payload) { sql << payload[:sql] if payload[:sql].include?('warehouse_returns') }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
        report.returns_to_shelter(Reporting::Housed.where(id: [returner.id, early_returner.id]))
      end

      expect(sql).not_to be_empty
      expect(sql).to all(match(/"warehouse_returns"\."client_id" (IN|=)/))
    end
  end
end
