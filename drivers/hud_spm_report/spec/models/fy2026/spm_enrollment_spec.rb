###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative './shared_context'

RSpec.describe HudSpmReport::Fy2026::SpmEnrollment, type: :model, exclude_fixpoints: true do
  include_context '2026 SPM test setup'

  describe '.create_enrollment_set' do
    before do
      @project = create_project(project_type: 0)
      @household_members = []
      build_household(
        projects: [@project],
        entry_date: '2022-01-01'.to_date,
        exit_date: nil,
        members: 2,
        household_id: 'income-household',
        date_to_street_essh: '2022-01-01'.to_date,
        include_move_in: true,
        move_in_offset: 5,
      ) do |client, enrollment|
        @household_members << { client: client, enrollment: enrollment }
      end

      @head = @household_members.find { |member| member[:enrollment].relationship_to_hoh == 1 }
      @child = @household_members.find { |member| member[:enrollment].relationship_to_hoh != 1 }
      @child[:enrollment].update(DateToStreetESSH: nil)
      @child[:client].update!(dob: Date.parse('2012-04-05'))

      create(
        :hud_income_benefit,
        enrollment: @head[:enrollment],
        data_source: @head[:enrollment].data_source,
        data_collection_stage: 1,
        information_date: @head[:enrollment].entry_date,
        earned_amount: 200,
        other_income_amount: 100,
        total_monthly_income: 300,
      )
      add_income_snapshot(
        enrollment: @head[:enrollment],
        information_date: '2023-01-15'.to_date,
        data_collection_stage: 5,
        earned_amount: 400,
        other_income_amount: 150,
      )

      @report = setup_report([@project.id], ['Measure 1'])
      @spm_enrollments = @report.spm_enrollments.index_by(&:client_id)
    end

    it 'captures income deltas for stayers' do
      hoh_spm = @spm_enrollments.fetch(@head[:enrollment].destination_client.id)
      expect(hoh_spm.previous_earned_income).to eq(200)
      expect(hoh_spm.current_earned_income).to eq(400)
      expect(hoh_spm.previous_non_employment_income).to eq(100)
      expect(hoh_spm.current_non_employment_income).to eq(150)
      expect(hoh_spm.previous_total_income).to eq(300)
      expect(hoh_spm.current_total_income).to eq(550)
    end

    it 'propagates head of household homelessness data to household members' do
      child_spm = @spm_enrollments.fetch(@child[:enrollment].destination_client.id)
      expect(child_spm.start_of_homelessness).to eq(Date.parse('2022-01-01'))
      expect(child_spm.move_in_date).to eq(@head[:enrollment].move_in_date)
    end
  end

  describe '.create_enrollment_set data isolation' do
    it 'correctly isolates contexts by data_source_id when EnrollmentIDs collide' do
      ds1 = create(:source_data_source)
      ds2 = create(:source_data_source)
      shared_id = 'ENR-COLLISION-123'

      # The report filter's viewable_by applies non_confidential, which inner-joins the organization
      organization1 = create(:hud_organization, data_source: ds1)
      organization2 = create(:hud_organization, data_source: ds2)

      project1 = create(:hud_project, data_source: ds1, organization: organization1, ProjectType: 0)
      create(:hud_project_coc, project: project1, data_source: ds1, CoCCode: 'MA-500')

      project2 = create(:hud_project, data_source: ds2, organization: organization2, ProjectType: 0)
      create(:hud_project_coc, project: project2, data_source: ds2, CoCCode: 'MA-500')

      client1 = create(:hud_client, data_source: ds1, dob: Date.parse('1990-01-01'))
      create(:warehouse_client, source: client1)
      create(:hud_enrollment, data_source: ds1, EnrollmentID: shared_id, PersonalID: client1.PersonalID, ProjectID: project1.ProjectID, EnrollmentCoC: 'MA-500', EntryDate: '2022-01-01')

      client2 = create(:hud_client, data_source: ds2, dob: Date.parse('1970-01-01'))
      create(:warehouse_client, source: client2)
      create(:hud_enrollment, data_source: ds2, EnrollmentID: shared_id, PersonalID: client2.PersonalID, ProjectID: project2.ProjectID, EnrollmentCoC: 'MA-500', EntryDate: '2022-01-01')

      report = setup_report([project1.id, project2.id])

      spm_enrollments = HudSpmReport::Fy2026::SpmEnrollment.where(report_instance: report).index_by(&:data_source_id)

      expect(spm_enrollments.count).to eq(2)

      # We expect this to fail if the bug exists (one will have the wrong age due to collision)
      expect(spm_enrollments[ds1.id].age).to eq(32)
      expect(spm_enrollments[ds2.id].age).to eq(52)
    end
  end

  describe '.search_clients' do
    let!(:hmis_ds) { create(:hmis_primary_data_source) }
    let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
    let!(:restricted_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Restrictedfirst', last_name: 'Restrictedlast') }
    let!(:open_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Openfirst', last_name: 'Openlast') }
    let!(:restricted_enrollment) do
      HudSpmReport::Fy2026::SpmEnrollment.new(
        first_name: restricted_client.first_name, last_name: restricted_client.last_name,
        personal_id: restricted_client.personal_id, client_id: restricted_client.id
      ).tap { |record| record.save!(validate: false) }
    end
    let!(:open_enrollment) do
      HudSpmReport::Fy2026::SpmEnrollment.new(
        first_name: open_client.first_name, last_name: open_client.last_name,
        personal_id: open_client.personal_id, client_id: open_client.id
      ).tap { |record| record.save!(validate: false) }
    end

    before { restricted_client.mark_as_restricted!(user: hmis_user) }

    it 'excludes a restricted client from a name search' do
      results = HudSpmReport::Fy2026::SpmEnrollment.search_clients(HudSpmReport::Fy2026::SpmEnrollment.all, 'Restrictedlast')
      expect(results).not_to include(restricted_enrollment)
    end

    it 'still returns a non-restricted client from a name search' do
      results = HudSpmReport::Fy2026::SpmEnrollment.search_clients(HudSpmReport::Fy2026::SpmEnrollment.all, 'Openlast')
      expect(results).to include(open_enrollment)
    end

    it 'still returns a restricted client from an exact personal_id search' do
      results = HudSpmReport::Fy2026::SpmEnrollment.search_clients(HudSpmReport::Fy2026::SpmEnrollment.all, restricted_enrollment.personal_id)
      expect(results).to include(restricted_enrollment)
    end

    context 'when the viewer can view restricted clients' do
      let!(:p1) { create(:hud_project, data_source: hmis_ds) }
      let!(:p2) { create(:hud_project, data_source: hmis_ds) }
      let(:viewer_role) { create(:role, can_view_clients: true, can_view_restricted_clients: true) }

      before { create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: restricted_client.PersonalID, ProjectID: p1.ProjectID) }

      it 'returns the restricted client from a name search when the permission is at its project' do
        viewer = create(:acl_user)
        grant_project_access(viewer, viewer_role, [p1], mode: :acl)

        results = HudSpmReport::Fy2026::SpmEnrollment.search_clients(HudSpmReport::Fy2026::SpmEnrollment.all, 'Restrictedlast', viewer: viewer)
        expect(results).to contain_exactly(restricted_enrollment)
      end

      it 'excludes it when the permission is only at another project' do
        viewer = create(:acl_user)
        grant_project_access(viewer, viewer_role, [p2], mode: :acl)

        results = HudSpmReport::Fy2026::SpmEnrollment.search_clients(HudSpmReport::Fy2026::SpmEnrollment.all, 'Restrictedlast', viewer: viewer)
        expect(results).to be_empty
      end
    end
  end
end
