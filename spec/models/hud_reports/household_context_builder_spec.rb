###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HudReports::HouseholdContextBuilder, type: :model do
  let(:report) { create(:hud_reports_report_instance, start_date: '2020-01-01', end_date: '2020-12-31') }
  let(:generator) do
    instance_double(
      HudReports::GeneratorBase,
      client_scope: GrdaWarehouse::Hud::Client.all,
      report_scope_source: GrdaWarehouse::ServiceHistoryEnrollment.entry,
      base_enrollment_scope: GrdaWarehouse::ServiceHistoryEnrollment.entry.
        where(client_id: GrdaWarehouse::Hud::Client.all).
        merge(GrdaWarehouse::ServiceHistoryEnrollment.entry.open_between(
                start_date: report.start_date,
                end_date: report.end_date,
              )),
    )
  end

  let!(:data_source) { create(:data_source_fixed_id) }
  let!(:organization) { create(:hud_organization, data_source: data_source) }
  let!(:project) { create(:hud_project, data_source: data_source, organization: organization, ProjectType: 0) } # ES-Entry/Exit

  # Clients: HoH (Adult) + Child
  let(:client_hoh) { create_client_with_warehouse_link(dob: 40.years.ago) }
  let(:client_child) { create_client_with_warehouse_link(dob: 10.years.ago) }

  def create_client_with_warehouse_link(dob:)
    source_client = create(:hud_client, data_source: data_source, DOB: dob)
    dest_client = create(:hud_client, data_source: data_source, DOB: dob)
    create(:warehouse_client, source: source_client, destination: dest_client)
    create(:grda_warehouse_warehouse_clients_processed, client_id: dest_client.id, warehouse_client: GrdaWarehouse::WarehouseClient.last)
    source_client
  end

  # HUD Enrollments
  let!(:hud_enrollment_hoh) do
    create(:hud_enrollment,
           PersonalID: client_hoh.PersonalID,
           ProjectID: project.ProjectID,
           HouseholdID: 'HH123',
           RelationshipToHoH: 1, # Self (HoH)
           EntryDate: '2020-01-01',
           data_source_id: data_source.id)
  end

  let!(:hud_enrollment_child) do
    create(:hud_enrollment,
           PersonalID: client_child.PersonalID,
           ProjectID: project.ProjectID,
           HouseholdID: 'HH123',
           RelationshipToHoH: 2, # Child
           EntryDate: '2020-01-01',
           data_source_id: data_source.id)
  end

  before do
    # Generate ServiceHistoryEnrollment records from HUD records
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  let(:enrollment_hoh) { GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: hud_enrollment_hoh.EnrollmentID) }
  let(:enrollment_child) { GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: hud_enrollment_child.EnrollmentID) }

  subject(:builder) { described_class.new(generator, report, enrollment_scope: generator.base_enrollment_scope) }

  describe '#call' do
    it 'creates a context for each enrollment in the household' do
      expect { builder.call }.to change(HudReports::HouseholdContext, :count).by(2)
    end

    it 'assigns correct household attributes' do
      builder.call
      contexts = HudReports::HouseholdContext.where(household_id: 'HH123')

      expect(contexts.pluck(:household_type).uniq).to eq(['adults_and_children'])
      expect(contexts.pluck(:hoh_entry_date).uniq).to eq([Date.parse('2020-01-01')])
    end

    it 'identifies the Head of Household' do
      builder.call
      hoh_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_hoh.id)
      child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)

      expect(hoh_context.is_hoh).to be true
      expect(child_context.is_hoh).to be false
      expect(child_context.hoh_destination_client_id).to eq(client_hoh.destination_client.id)
    end

    context 'when re-running (idempotency)' do
      before do
        create(:hud_reports_household_context, report_instance: report)
      end

      it 'clears previous contexts' do
        expect { builder.call }.to change(HudReports::HouseholdContext, :count).from(1).to(2)
      end
    end

    context 'with chronic status inheritance' do
      before do
        # Mark HoH as chronic in source data
        hud_enrollment_hoh.update!(
          DisablingCondition: 1,
          ContinuouslyHomelessOneYear: 1,
          TimesHomelessPastThreeYears: 4,
          MonthsHomelessPastThreeYears: 112, # 112 = 12 months
        )
        # Re-rebuild to pick up changes
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).rebuild_service_history!
      end

      it 'passes chronic status from HoH to the child' do
        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_chronic_status).to be true
      end

      it 'passes chronic status from another adult to the child if HoH is not chronic' do
        # HoH not chronic
        hud_enrollment_hoh.update!(DisablingCondition: 0)
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).rebuild_service_history!

        # Add another adult who is chronic
        adult_2 = create_client_with_warehouse_link(dob: 30.years.ago)
        create(:hud_enrollment,
               PersonalID: adult_2.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 3, # Spouse/Partner
               EntryDate: '2020-01-01',
               DisablingCondition: 1,
               ContinuouslyHomelessOneYear: 1,
               TimesHomelessPastThreeYears: 4,
               MonthsHomelessPastThreeYears: 112,
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_chronic_status).to be true
      end

      it 'passes indeterminate chronic status (DK/R) from HoH to the child' do
        # HoH has DK/R
        hud_enrollment_hoh.update!(DisablingCondition: 8) # 8 = DK
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).create_service_history!(true)

        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_chronic_detail).to eq('dk_or_r')
      end
    end

    context 'with move-in date inheritance' do
      before do
        hud_enrollment_hoh.update!(MoveInDate: '2020-06-01')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).create_service_history!(true)
      end

      it 'inherits HoH move-in date when member is present' do
        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_move_in_date).to eq(Date.parse('2020-06-01'))
        expect(child_context.hoh_move_in_date).to eq(Date.parse('2020-06-01'))
      end

      it 'uses own entry date when joining after HoH move-in' do
        # Child joins in July
        hud_enrollment_child.update!(EntryDate: '2020-07-01')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_child.id).create_service_history!(true)

        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_move_in_date).to eq(Date.parse('2020-07-01'))
      end
    end

    context 'with different household types' do
      it 'identifies adults only households' do
        # Remove child and add another adult
        GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_enrollment_child.EnrollmentID).delete_all
        hud_enrollment_child.destroy
        adult_2 = create_client_with_warehouse_link(dob: 30.years.ago)
        create(:hud_enrollment,
               PersonalID: adult_2.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 3,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        expect(HudReports::HouseholdContext.pluck(:household_type).uniq).to eq(['adults_only'])
      end

      it 'identifies children only households' do
        # Change HoH to child
        GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_enrollment_hoh.EnrollmentID).delete_all
        hud_enrollment_hoh.destroy

        child_2 = create_client_with_warehouse_link(dob: 12.years.ago)
        create(:hud_enrollment,
               PersonalID: child_2.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 1,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        expect(HudReports::HouseholdContext.pluck(:household_type).uniq).to eq(['children_only'])
      end

      it 'categorizes as unknown if an adult household has a member with a missing DOB' do
        # Remove the child and add an adult with no DOB
        GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_enrollment_child.EnrollmentID).delete_all
        hud_enrollment_child.destroy
        unknown_adult = create_client_with_warehouse_link(dob: nil)
        create(:hud_enrollment,
               PersonalID: unknown_adult.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 3,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        # One 40yo adult + one unknown = unknown type
        expect(HudReports::HouseholdContext.pluck(:household_type).uniq).to eq(['unknown'])
      end

      it 'categorizes as unknown if a child household has a member with a missing DOB' do
        # Change HoH to child and remove the adult HoH
        GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_enrollment_hoh.EnrollmentID).delete_all
        hud_enrollment_hoh.destroy

        child_2 = create_client_with_warehouse_link(dob: 12.years.ago)
        create(:hud_enrollment,
               PersonalID: child_2.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 1,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        # Child 10yo (from let) + Child 12yo + Unknown age member
        unknown_member = create_client_with_warehouse_link(dob: nil)
        create(:hud_enrollment,
               PersonalID: unknown_member.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 3,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        expect(HudReports::HouseholdContext.pluck(:household_type).uniq).to eq(['unknown'])
      end

      it 'still categorizes as adults_and_children if both are present even with an unknown age member' do
        # HoH (40yo) + Child (10yo) + Unknown age member
        unknown_member = create_client_with_warehouse_link(dob: nil)
        create(:hud_enrollment,
               PersonalID: unknown_member.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH123',
               RelationshipToHoH: 3,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        builder.call
        # Adults + Children present, so it's known even if one member is missing DOB
        expect(HudReports::HouseholdContext.pluck(:household_type).uniq).to eq(['adults_and_children'])
      end
    end

    context 'with date_to_street inheritance' do
      before do
        hud_enrollment_hoh.update!(DateToStreetESSH: '2019-12-01')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).create_service_history!(true)
      end

      it 'inherits HoH date_to_street for children with same entry date' do
        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_date_to_street).to eq(Date.parse('2019-12-01'))
        expect(child_context.hoh_date_to_street).to eq(Date.parse('2019-12-01'))
      end

      it 'does not inherit HoH date_to_street for children with different entry date' do
        # Child joins a day later
        hud_enrollment_child.update!(EntryDate: '2020-01-02')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_child.id).create_service_history!(true)

        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        expect(child_context.inherited_date_to_street).to be_nil
      end

      it 'caps inherited date_to_street at child DOB' do
        # Child born AFTER the homelessness started
        hud_enrollment_child.update!(EntryDate: '2020-01-01')
        client_child.update!(DOB: '2019-12-15')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_child.id).create_service_history!(true)

        builder.call
        child_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_child.id)
        # Should be capped at DOB
        expect(child_context.inherited_date_to_street).to eq(Date.parse('2019-12-15'))
      end
    end

    context 'with synthetic household IDs' do
      let(:generator_synthetic) do
        instance_double(
          HudReports::GeneratorBase,
          client_scope: GrdaWarehouse::Hud::Client.where(id: [client_hoh.destination_client.id]),
          report_scope_source: GrdaWarehouse::ServiceHistoryEnrollment.entry,
          base_enrollment_scope: GrdaWarehouse::ServiceHistoryEnrollment.entry.
            where(client_id: GrdaWarehouse::Hud::Client.where(id: [client_hoh.destination_client.id])).
            merge(GrdaWarehouse::ServiceHistoryEnrollment.entry.open_between(
                    start_date: report.start_date,
                    end_date: report.end_date,
                  )),
        )
      end

      before do
        # Remove household_id from HUD enrollment and rebuild
        hud_enrollment_hoh.update!(HouseholdID: nil)
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).create_service_history!(true)
      end

      it 'generates a synthetic ID using enrollment_group_id' do
        described_class.new(generator_synthetic, report, enrollment_scope: generator_synthetic.base_enrollment_scope).call
        expect(HudReports::HouseholdContext.last.household_id).to eq("#{hud_enrollment_hoh.EnrollmentID}*HH")
      end
    end

    context 'with parenting youth' do
      let(:youth_hoh) { create_client_with_warehouse_link(dob: 20.years.ago) }
      let(:child) { create_client_with_warehouse_link(dob: 2.years.ago) }

      let!(:hud_enrollment_youth) do
        create(:hud_enrollment,
               PersonalID: youth_hoh.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH-YOUTH',
               RelationshipToHoH: 1,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      let!(:hud_enrollment_child_2) do
        create(:hud_enrollment,
               PersonalID: child.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH-YOUTH',
               RelationshipToHoH: 2,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      before do
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.where(id: [hud_enrollment_youth.id, hud_enrollment_child_2.id]).each(&:rebuild_service_history!)
      end

      let(:enrollment_youth) { GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: hud_enrollment_youth.EnrollmentID) }

      let(:generator_youth) do
        instance_double(
          HudReports::GeneratorBase,
          client_scope: GrdaWarehouse::Hud::Client.where(id: [youth_hoh.destination_client.id, child.destination_client.id]),
          report_scope_source: GrdaWarehouse::ServiceHistoryEnrollment.entry,
          base_enrollment_scope: GrdaWarehouse::ServiceHistoryEnrollment.entry.
            where(client_id: GrdaWarehouse::Hud::Client.where(id: [youth_hoh.destination_client.id, child.destination_client.id])).
            merge(GrdaWarehouse::ServiceHistoryEnrollment.entry.open_between(
                    start_date: report.start_date,
                    end_date: report.end_date,
                  )),
        )
      end

      it 'identifies the HoH as a parenting youth' do
        described_class.new(generator_youth, report, enrollment_scope: generator_youth.base_enrollment_scope).call
        youth_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_youth.id)
        expect(youth_context.is_parenting_youth).to be true
      end

      it 'does not identify as parenting youth if there is a member over 25' do
        # Add a 40 year old member
        adult_over_25 = create_client_with_warehouse_link(dob: 40.years.ago)
        create(:hud_enrollment,
               PersonalID: adult_over_25.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH-YOUTH',
               RelationshipToHoH: 3,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)

        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        described_class.new(generator, report, enrollment_scope: generator.base_enrollment_scope).call
        youth_context = HudReports::HouseholdContext.find_by(service_history_enrollment_id: enrollment_youth.id)
        expect(youth_context.is_parenting_youth).to be false
        expect(youth_context.non_youth_household).to be true
      end
    end

    describe 'context copying from source report' do
      let(:user) { create(:user) }
      let(:start_date) { Date.parse('2020-01-01') }
      let(:end_date) { Date.parse('2020-12-31') }
      let(:source_report) { create(:hud_reports_report_instance, user: user, start_date: start_date, end_date: end_date) }
      let(:target_report) { create(:hud_reports_report_instance, user: user, start_date: start_date, end_date: end_date) }

      # Create a simple test generator class to avoid instance_double issues
      let(:test_generator_class) do
        Class.new(HudReports::GeneratorBase) do
          attr_accessor :client_scope_override
          def client_scope(...)
            client_scope_override || super
          end

          def self.filter_class
            ::Filters::HudFilterBase
          end
        end
      end
      let(:source_generator) do
        test_generator_class.new(source_report).tap do |g|
          g.client_scope_override = GrdaWarehouse::Hud::Client.all
        end
      end

      before do
        # Create contexts in source report
        builder = described_class.new(source_generator, source_report, enrollment_scope: source_generator.base_enrollment_scope)
        builder.call
      end

      it 'copies relevant contexts from source report' do
        # Target report has subset of projects
        target_generator = test_generator_class.new(target_report)
        target_generator.client_scope_override = GrdaWarehouse::Hud::Client.where(id: client_hoh.destination_client.id)

        builder = described_class.new(target_generator, target_report, enrollment_scope: target_generator.base_enrollment_scope, source_report_id: source_report.id)
        builder.call

        # Verify contexts were copied with new report_instance_id
        expect(target_report.reload.household_contexts.count).to be > 0
        expect(target_report.household_contexts.pluck(:report_instance_id).uniq).to eq([target_report.id])

        # Verify context data matches source, for the one enrollment guaranteed to be in both
        # reports (client_child's context isn't copied, since target's scope excludes them)
        source_ctx = source_report.reload.household_contexts.find_by(service_history_enrollment_id: enrollment_hoh.id)
        target_ctx = target_report.household_contexts.find_by(service_history_enrollment_id: enrollment_hoh.id)
        expect(target_ctx.inherited_chronic_status).to eq(source_ctx.inherited_chronic_status)
        expect(target_ctx.inherited_move_in_date).to eq(source_ctx.inherited_move_in_date)
      end

      it 'raises error if date ranges do not match' do
        mismatched_report = create(:hud_reports_report_instance,
                                   start_date: start_date + 1.day,
                                   end_date: end_date)

        builder = described_class.new(source_generator, mismatched_report, enrollment_scope: source_generator.base_enrollment_scope, source_report_id: source_report.id)

        expect { builder.call }.to raise_error(ArgumentError, /date ranges don't match/)
      end
    end

    context 'with multiple HoH enrollments (Anchor HoH selection)' do
      let(:hoh_client) { create_client_with_warehouse_link(dob: 40.years.ago) }
      let(:child_client) { create_client_with_warehouse_link(dob: 10.years.ago) }

      # Create multiple HoH enrollments for the same household
      # Enrollment 1: Historical (2018), has move-in
      let!(:hud_hoh_1) do
        e = create(:hud_enrollment,
                   PersonalID: hoh_client.PersonalID,
                   ProjectID: project.ProjectID,
                   HouseholdID: 'HH-MULTI',
                   RelationshipToHoH: 1,
                   EntryDate: '2018-01-01',
                   MoveInDate: '2018-02-01',
                   data_source_id: data_source.id)
        create(:hud_exit, data_source: data_source, EnrollmentID: e.EnrollmentID, PersonalID: e.PersonalID, ExitDate: '2018-12-31')
        e
      end

      # Enrollment 2: More recent (2019), no move-in
      let!(:hud_hoh_2) do
        e = create(:hud_enrollment,
                   PersonalID: hoh_client.PersonalID,
                   ProjectID: project.ProjectID,
                   HouseholdID: 'HH-MULTI',
                   RelationshipToHoH: 1,
                   EntryDate: '2019-01-01',
                   data_source_id: data_source.id)
        create(:hud_exit, data_source: data_source, EnrollmentID: e.EnrollmentID, PersonalID: e.PersonalID, ExitDate: '2019-12-31')
        e
      end

      # Enrollment 3: Active in report (2020), no move-in
      let!(:hud_hoh_3) do
        create(:hud_enrollment,
               PersonalID: hoh_client.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH-MULTI',
               RelationshipToHoH: 1,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      # Current Child enrollment
      let!(:hud_child_multi) do
        create(:hud_enrollment,
               PersonalID: child_client.PersonalID,
               ProjectID: project.ProjectID,
               HouseholdID: 'HH-MULTI',
               RelationshipToHoH: 2,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      before do
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
      end

      it 'prioritizes the active HoH enrollment even if historical ones have more data' do
        # hud_hoh_1 has a move-in date, but hud_hoh_3 is active.
        # Inheritance should come from hud_hoh_3.
        builder.call
        child_ctx = HudReports::HouseholdContext.find_by(source_enrollment_id: hud_child_multi.id)
        expect(child_ctx.hoh_service_history_enrollment_id).to eq(GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: hud_hoh_3.EnrollmentID).id)
      end

      it 'prioritizes the most recent HoH if none are active' do
        # Change report date to 2021 so none are active
        report.update!(start_date: '2021-01-01', end_date: '2021-12-31')
        # We need to include these historical enrollments in the scope for the builder to process them,
        # but the builder's lookback (2 years by default in specs, but 7 years in SPM) will find them.
        # The enrollment_scope provided to builder defines which SHEs get a Context record.
        # Let's ensure our test SHE is in the scope.
        scope = GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_child_multi.EnrollmentID)
        described_class.new(generator, report, enrollment_scope: scope).call

        child_ctx = HudReports::HouseholdContext.find_by(source_enrollment_id: hud_child_multi.id)
        # Should pick hud_hoh_3 as it has the latest entry date (2020-01-01) among the three.
        expect(child_ctx.hoh_entry_date).to eq(Date.parse('2020-01-01'))
      end

      it 'prioritizes HoH with move-in date if entry dates are the same' do
        # Make hoh_2 and hoh_3 have same entry date, but hoh_2 has move-in
        # and ensure both are exited before 2021
        hud_hoh_3.update!(EntryDate: hud_hoh_2.EntryDate)
        create(:hud_exit, data_source: data_source, EnrollmentID: hud_hoh_3.EnrollmentID, PersonalID: hud_hoh_3.PersonalID, ExitDate: '2019-12-31')
        hud_hoh_2.update!(MoveInDate: '2019-02-01')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

        # Make none active
        report.update!(start_date: '2021-01-01', end_date: '2021-12-31')
        scope = GrdaWarehouse::ServiceHistoryEnrollment.where(enrollment_group_id: hud_child_multi.EnrollmentID)
        described_class.new(generator, report, enrollment_scope: scope).call

        child_ctx = HudReports::HouseholdContext.find_by(source_enrollment_id: hud_child_multi.id)
        expect(child_ctx.hoh_service_history_enrollment_id).to eq(GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: hud_hoh_2.EnrollmentID).id)
      end
    end

    context 'with custom enrollment_scope' do
      let(:custom_scope) { GrdaWarehouse::ServiceHistoryEnrollment.where(id: [enrollment_hoh.id]) }

      it 'uses provided scope instead of generator discovery' do
        builder = described_class.new(generator, report, enrollment_scope: custom_scope)
        builder.call

        # Should only build context for enrollments in custom scope
        report.reload
        expect(report.household_contexts.count).to eq(1)
        expect(report.household_contexts.first.service_history_enrollment_id).to eq(enrollment_hoh.id)
      end
    end

    context 'when no member has RelationshipToHoH = 1 (missing HoH)' do
      before do
        # Both members are non-HoH; common data quality issue in real imports
        hud_enrollment_hoh.update!(RelationshipToHoH: 3)
        hud_enrollment_child.update!(RelationshipToHoH: 3)
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
      end

      it 'does not raise and still creates a context for each enrollment' do
        expect { builder.call }.not_to raise_error
        expect(report.reload.household_contexts.count).to eq(2)
      end

      it 'leaves all hoh_* fields nil' do
        builder.call
        report.reload.household_contexts.each do |ctx|
          expect(ctx.is_hoh).to be false
          expect(ctx.hoh_destination_client_id).to be_nil
          expect(ctx.hoh_entry_date).to be_nil
          expect(ctx.hoh_service_history_enrollment_id).to be_nil
        end
      end

      it 'falls back to each member own chronic status' do
        builder.call
        report.reload.household_contexts.each do |ctx|
          # With no HoH, hoh_entry_date is nil so no household-level inheritance can fire;
          # each member falls back to their own raw chronic status.
          expect(ctx.inherited_chronic_status).to eq(ctx.member_chronic_status || false)
        end
      end
    end

    context 'NBN activity filtering (Method 2)' do
      # Use a separate ES-NBN project (ProjectType: 1) for these tests.
      let!(:nbn_project) { create(:hud_project, data_source: data_source, organization: organization, ProjectType: 1) }

      let(:nbn_adult) { create_client_with_warehouse_link(dob: 30.years.ago) }
      let(:nbn_child) { create_client_with_warehouse_link(dob: 8.years.ago) }

      let!(:nbn_enrollment_adult) do
        create(:hud_enrollment,
               PersonalID: nbn_adult.PersonalID,
               ProjectID: nbn_project.ProjectID,
               HouseholdID: 'HH-NBN',
               RelationshipToHoH: 1,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      let!(:nbn_enrollment_child) do
        create(:hud_enrollment,
               PersonalID: nbn_child.PersonalID,
               ProjectID: nbn_project.ProjectID,
               HouseholdID: 'HH-NBN',
               RelationshipToHoH: 2,
               EntryDate: '2020-01-01',
               data_source_id: data_source.id)
      end

      before do
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.where(
          id: [nbn_enrollment_adult.id, nbn_enrollment_child.id],
        ).each(&:rebuild_service_history!)
      end

      let(:nbn_she_adult) { GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: nbn_enrollment_adult.EnrollmentID) }
      let(:nbn_she_child) { GrdaWarehouse::ServiceHistoryEnrollment.find_by(enrollment_group_id: nbn_enrollment_child.EnrollmentID) }

      let(:nbn_generator) do
        instance_double(
          HudReports::GeneratorBase,
          client_scope: GrdaWarehouse::Hud::Client.where(
            id: [nbn_adult.destination_client.id, nbn_child.destination_client.id],
          ),
          report_scope_source: GrdaWarehouse::ServiceHistoryEnrollment.entry,
          base_enrollment_scope: GrdaWarehouse::ServiceHistoryEnrollment.entry.
            where(client_id: GrdaWarehouse::Hud::Client.where(
              id: [nbn_adult.destination_client.id, nbn_child.destination_client.id],
            )).
            merge(GrdaWarehouse::ServiceHistoryEnrollment.entry.open_between(
                    start_date: report.start_date,
                    end_date: report.end_date,
                  )),
        )
      end

      def create_bed_night_for(she, date:)
        GrdaWarehouse::ServiceHistoryService.create!(
          service_history_enrollment_id: she.id,
          client_id: she.client_id,
          date: date,
          record_type: 'service',
          service_type: 200,
          project_type: she.project_type,
        )
      end

      it 'excludes an enrolled adult with no bed-night service from household composition' do
        # Neither member has bed-night services or an exit, so both fail Method 2 → no active members → unknown.
        described_class.new(nbn_generator, report, enrollment_scope: nbn_generator.base_enrollment_scope).call
        contexts = HudReports::HouseholdContext.where(household_id: 'HH-NBN')
        expect(contexts.pluck(:household_type).uniq).to eq(['unknown'])
      end

      it 'treats an adult who exited within the report range as active even without a bed-night service' do
        # Exit during report range satisfies Method 2
        create(:hud_exit,
               data_source: data_source,
               EnrollmentID: nbn_enrollment_adult.EnrollmentID,
               PersonalID: nbn_enrollment_adult.PersonalID,
               ExitDate: '2020-03-01')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(nbn_enrollment_adult.id).rebuild_service_history!
        create_bed_night_for(nbn_she_child, date: '2020-06-15')

        described_class.new(nbn_generator, report, enrollment_scope: nbn_generator.base_enrollment_scope).call
        contexts = HudReports::HouseholdContext.where(household_id: 'HH-NBN')
        expect(contexts.pluck(:household_type).uniq).to eq(['adults_and_children'])
      end

      it 'correctly identifies children_only when only child has a bed-night service' do
        create_bed_night_for(nbn_she_child, date: '2020-06-15')
        # Adult has no service → not active

        described_class.new(nbn_generator, report, enrollment_scope: nbn_generator.base_enrollment_scope).call
        contexts = HudReports::HouseholdContext.where(household_id: 'HH-NBN')
        expect(contexts.pluck(:household_type).uniq).to eq(['children_only'])
      end

      it 'does not count a bed-night outside the report date range as active' do
        # Bed-night is before report start (2020-01-01) → still fails Method 2
        create_bed_night_for(nbn_she_adult, date: '2019-12-31')
        create_bed_night_for(nbn_she_child, date: '2019-12-31')

        described_class.new(nbn_generator, report, enrollment_scope: nbn_generator.base_enrollment_scope).call
        contexts = HudReports::HouseholdContext.where(household_id: 'HH-NBN')
        expect(contexts.pluck(:household_type).uniq).to eq(['unknown'])
      end

      it 'does not count an exit outside the report date range as active' do
        # Exit before report start does not satisfy Method 2
        create(:hud_exit,
               data_source: data_source,
               EnrollmentID: nbn_enrollment_adult.EnrollmentID,
               PersonalID: nbn_enrollment_adult.PersonalID,
               ExitDate: '2019-12-15')
        GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(nbn_enrollment_adult.id).rebuild_service_history!
        create_bed_night_for(nbn_she_child, date: '2020-06-15')

        described_class.new(nbn_generator, report, enrollment_scope: nbn_generator.base_enrollment_scope).call
        contexts = HudReports::HouseholdContext.where(household_id: 'HH-NBN')
        expect(contexts.pluck(:household_type).uniq).to eq(['children_only'])
      end
    end

    # 9014 item 1. Nightly processing can rebuild an enrollment's service history while the SPM runs.
    # A rebuild replaces the entry row with a new one (new id), so the household context build must
    # still recognize the enrollment after the universe snapshot was taken.
    #
    # Transactional: the race is about which rows the builder recognizes, not about isolation. The
    # snapshot read finishes before the rebuild in both modes; outside a transaction the snapshot
    # would run under REPEATABLE READ, which doesn't change what is read afterwards.
    context 'when an enrollment is rebuilt after the universe snapshot (9014)' do
      let(:child_contexts) do
        HudReports::HouseholdContext.where(
          report_instance_id: report.id,
          source_enrollment_id: hud_enrollment_child.id,
        )
      end

      def rebuild_child_service_history
        rebuilder = GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_child.id)
        rebuilder.create_service_history!(true)
      end

      # Seam: run the rebuild at the point where a concurrent rebuild would land, right after the
      # universe is read and before households are loaded.
      def rebuild_child_after_universe_snapshot
        allow(builder).to receive(:snapshot_universe!).and_wrap_original do |original|
          snapshot = original.call
          rebuild_child_service_history
          snapshot
        end
      end

      it 'keeps a household context for an enrollment rebuilt after the universe snapshot' do
        entry_id_before_rebuild = enrollment_child.id
        rebuild_child_after_universe_snapshot

        builder.call

        entry_id_after_rebuild = GrdaWarehouse::ServiceHistoryEnrollment.entry.
          find_by(enrollment_group_id: hud_enrollment_child.EnrollmentID).
          id
        # Guard: the scenario really replaced the entry row
        expect(entry_id_after_rebuild).not_to eq(entry_id_before_rebuild)
        expect(child_contexts.count).to eq(1)
      end

      it 'builds one context per enrollment when nothing is rebuilt during the run' do
        builder.call

        expect(child_contexts.count).to eq(1)
        expect(report.household_contexts.count).to eq(2)
      end

      context 'when the rebuild moves the enrollment into a household processed later' do
        let(:client_other_hoh) { create_client_with_warehouse_link(dob: 35.years.ago) }
        let!(:hud_enrollment_other_hoh) do
          create(:hud_enrollment,
                 PersonalID: client_other_hoh.PersonalID,
                 ProjectID: project.ProjectID,
                 HouseholdID: 'HH999',
                 RelationshipToHoH: 1,
                 EntryDate: '2020-01-01',
                 data_source_id: data_source.id)
        end

        before do
          GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_other_hoh.id).rebuild_service_history!
        end

        # Seam: one household per batch, and the child moves to HH999 right after HH123 is built,
        # so the rebuilt row is loaded again with HH999.
        def move_child_after_first_household
          allow(builder).to receive(:batch_size).and_return(1)
          households_built = 0
          allow(builder).to receive(:build_contexts_for_household).and_wrap_original do |original, **kwargs|
            contexts = original.call(**kwargs)
            households_built += 1
            if households_built == 1
              hud_enrollment_child.update!(HouseholdID: 'HH999')
              rebuild_child_service_history
            end
            contexts
          end
        end

        it 'keeps one household context for the enrollment' do
          move_child_after_first_household

          builder.call

          rebuilt_child_household = GrdaWarehouse::ServiceHistoryEnrollment.entry.
            find_by(enrollment_group_id: hud_enrollment_child.EnrollmentID).
            household_id
          # Guard: the scenario really moved the child into the later household
          expect(rebuilt_child_household).to eq('HH999')
          expect(builder).to have_received(:build_contexts_for_household).twice
          expect(child_contexts.count).to eq(1)
          expect(child_contexts.first.household_id).to eq('HH123')
        end
      end

      context 'when a stale entry row from a client split is left behind' do
        let(:previous_destination_client) { create(:hud_client, data_source: data_source) }

        # The rebuild only deletes rows under the enrollment's current destination client, so a row
        # filed under the pre-split destination client survives next to the newly inserted one.
        def leave_stale_child_row
          enrollment_child.update!(client_id: previous_destination_client.id)
          rebuild_child_service_history
        end

        it 'builds the context from the newest entry row' do
          stale_row_id = enrollment_child.id
          leave_stale_child_row

          builder.call

          child_entry_row_ids = GrdaWarehouse::ServiceHistoryEnrollment.entry.
            where(enrollment_group_id: hud_enrollment_child.EnrollmentID).
            pluck(:id)
          # Guard: both the stale row and the rebuilt row exist
          expect(child_entry_row_ids.size).to eq(2)
          expect(child_contexts.count).to eq(1)
          expect(child_contexts.first.service_history_enrollment_id).to eq((child_entry_row_ids - [stale_row_id]).first)
        end

        context 'when the stale row belongs to the head of household' do
          def rebuild_hoh_service_history
            GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(hud_enrollment_hoh.id).create_service_history!(true)
          end

          # The HoH move-in date is corrected after the split, so the stale row still has the old date.
          def leave_stale_hoh_row_with_old_move_in_date
            project.update!(ProjectType: 3) # PH, so move-in dates apply
            hud_enrollment_hoh.update!(MoveInDate: '2020-03-01')
            rebuild_hoh_service_history
            enrollment_hoh.update!(client_id: previous_destination_client.id)
            hud_enrollment_hoh.update!(MoveInDate: '2020-05-01')
            rebuild_hoh_service_history
          end

          it 'inherits the move-in date from the newest HoH entry row' do
            leave_stale_hoh_row_with_old_move_in_date

            builder.call

            hoh_move_in_dates = GrdaWarehouse::ServiceHistoryEnrollment.entry.
              where(enrollment_group_id: hud_enrollment_hoh.EnrollmentID).
              pluck(:move_in_date)
            # Guard: both HoH rows exist, with different move-in dates
            expect(hoh_move_in_dates).to contain_exactly(Date.parse('2020-03-01'), Date.parse('2020-05-01'))
            expect(child_contexts.first.inherited_move_in_date).to eq(Date.parse('2020-05-01'))
          end
        end
      end
    end
  end
end
