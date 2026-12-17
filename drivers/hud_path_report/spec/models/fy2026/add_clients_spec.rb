###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../spec/shared_contexts/hud_enrollment_builders'

# 9014 item 2. PATH reads HUD source tables client by client for the whole run, so an import can
# change them underneath it. These examples pin how many queries each client costs (a shorter run
# overlaps nightly processing less often) and that each client's row comes from one read of the
# client's enrollments.
#
# Transactional: the report and the writes it races with are sequential in one session.
RSpec.describe HudPathReport::Generators::Fy2026::QuestionEightToSixteen, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:report_start) { Date.new(2025, 10, 1) }
  let(:report_end) { Date.new(2026, 9, 30) }
  let(:util) { HudHelper.util('2026') }
  let(:street_outreach) { util.project_type_number_from_code(:so).first }
  let(:path_funder_code) { HudPathReport::Generators::Fy2026::Base::PATH_FUNDER_CODE }
  def create_path_project
    project = create_project(project_type: street_outreach)
    create(
      :hud_funder,
      ProjectID: project.ProjectID,
      data_source_id: data_source.id,
      Funder: path_funder_code,
      StartDate: Date.new(2020, 1, 1),
    )
    project
  end

  let!(:path_project) { create_path_project }
  # In the report's project types, but not PATH-funded
  let!(:other_project) { create_project(project_type: street_outreach) }

  def create_path_client
    client = create_client_with_warehouse_link
    create_path_enrollment(client: client, entry_date: Date.new(2025, 11, 1), contact_date: Date.new(2025, 12, 1))
    client
  end

  # An enrollment that is active in PATH through one contact (a Current Living Situation and a PATH
  # service on the same day). Its contact dates are the PATH status date and that contact date.
  def create_path_enrollment(client:, entry_date:, contact_date:, project: path_project, **enrollment_options)
    enrollment = create_enrollment(
      client: client,
      project: project,
      entry_date: entry_date,
      ClientEnrolledInPATH: 1,
      DateOfPATHStatus: entry_date,
      **enrollment_options,
    )
    create(
      :hud_current_living_situation,
      data_source_id: data_source.id,
      EnrollmentID: enrollment.EnrollmentID,
      PersonalID: client.PersonalID,
      InformationDate: contact_date,
    )
    create(
      :hud_service,
      data_source_id: data_source.id,
      EnrollmentID: enrollment.EnrollmentID,
      PersonalID: client.PersonalID,
      DateProvided: contact_date,
      RecordType: util.record_type('PATH Service', true),
      TypeProvided: 1,
    )
    enrollment
  end

  def create_non_path_client
    client = create_client_with_warehouse_link
    create_enrollment(client: client, project: other_project, entry_date: Date.new(2025, 11, 1))
    client
  end

  def build_service_history
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  def new_report
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: report_start,
      end: report_end,
      coc_codes: ['MA-500'],
      project_type_codes: util.path_project_type_codes,
      enforce_one_year_range: false,
    )
    generator_class = HudPathReport::Generators::Fy2026::Generator
    report = HudReports::ReportInstance.from_filter(
      filter,
      generator_class.title,
      build_for_questions: [described_class.question_number],
    )
    report.update!(question_names: [described_class.question_number], started_at: Time.current)
    report
  end

  def question_for(report)
    generator = HudPathReport::Generators::Fy2026::Generator.new(report)
    described_class.new(generator, report)
  end

  def path_clients(report)
    HudPathReport::Fy2020::PathClient.where(report_instance_id: report.id)
  end

  describe 'query cost of adding clients' do
    # The budget covers add_clients, the per-client loop item 2 changes. The question's own cell
    # queries are left out because they don't depend on how clients are loaded. If the fix renames
    # add_clients, point this at its replacement.
    def queries_to_add_clients
      question = question_for(new_report)
      count_database_queries { question.send(:add_clients) }
    end

    before do
      create_path_client
      build_service_history
      # Warm-up run: the first run in a process loads things (roles, access groups) only once
      queries_to_add_clients
    end

    # Measured with this fixture: 25 queries per PATH client before item 2, 13 after (income
    # benefits 3, disabilities 2, and one each for enrollments, earlier enrollments in any
    # Enrollment CoC (new clients only), exits, PATH services and referrals, current living
    # situations, health/DV, project and client). The budget is the measured count, so it can't
    # grow back.
    let(:queries_per_path_client_budget) { 13 }

    it 'adds each PATH client within a fixed query budget' do
      2.times { create_path_client }
      build_service_history
      queries_for_three_clients = queries_to_add_clients

      3.times { create_path_client }
      build_service_history
      queries_for_six_clients = queries_to_add_clients

      queries_per_client = (queries_for_six_clients - queries_for_three_clients) / 3.0
      expect(queries_per_client).to be <= queries_per_path_client_budget
    end

    it 'adds no queries for clients in the selected project types who are not in a PATH-funded project' do
      queries_with_path_clients_only = queries_to_add_clients

      3.times { create_non_path_client }
      build_service_history
      queries_with_non_path_clients = queries_to_add_clients

      expect(queries_with_non_path_clients).to eq(queries_with_path_clients_only)
    end

    it 'reports PATH clients only' do
      3.times { create_non_path_client }
      build_service_history
      report = new_report

      question_for(report).run_question!

      expect(path_clients(report).count).to eq(1)
    end
  end

  describe 'report projects' do
    let(:report) { new_report }

    let(:other_path_project) { create_path_project }

    before do
      client = create_path_client
      create_path_enrollment(client: client, project: other_path_project, entry_date: Date.new(2026, 2, 1), contact_date: Date.new(2026, 2, 15))
      build_service_history
    end

    it 'includes the PATH clients of the report projects' do
      report.update!(project_ids: [path_project.id])

      question_for(report).run_question!

      expect(path_clients(report).count).to eq(1)
    end

    it 'reports a client in the report project on that project\'s enrollment, not another project\'s' do
      report.update!(project_ids: [path_project.id])

      question_for(report).run_question!

      expect(path_clients(report).pluck(:project_id)).to eq([path_project.id])
    end

    it 'includes no enrollments when the report has no projects' do
      report.update!(project_ids: [])

      question_for(report).run_question!

      expect(path_clients(report).count).to eq(0)
    end
  end

  # The report is filtered to MA-500. Per the FY2026 PATH spec, only PATH-funded stays count, and
  # its one geographic filter is the PATH enrollment's own Enrollment CoC (3.16).
  describe 'Enrollment CoC filter' do
    let(:client) { create_client_with_warehouse_link }
    let(:report) { new_report }

    def client_row
      path_clients(report).find_by(destination_client_id: client.destination_client.id)
    end

    it 'does not report a PATH enrollment in another CoC, even when the client has a later one' do
      create_path_enrollment(client: client, entry_date: Date.new(2025, 11, 1), contact_date: Date.new(2025, 12, 1))
      create_path_enrollment(
        client: client,
        entry_date: Date.new(2026, 3, 1),
        contact_date: Date.new(2026, 3, 15),
        enrollment_coc: 'MA-502',
      )
      build_service_history

      question_for(report).run_question!

      expect(client_row.first_date_in_program).to eq(Date.new(2025, 11, 1))
    end

    it 'does not report a client whose only PATH enrollment is in another CoC' do
      create_enrollment(client: client, project: other_project, entry_date: Date.new(2025, 11, 1))
      create_path_enrollment(
        client: client,
        entry_date: Date.new(2025, 11, 1),
        contact_date: Date.new(2025, 12, 1),
        enrollment_coc: 'MA-502',
      )
      build_service_history

      question_for(report).run_question!

      expect(client_row).to be_nil
    end

    # The spec doesn't say whether an earlier stay the Enrollment CoC filter leaves out counts, so
    # the report keeps its earlier behavior: an earlier active stay in any Enrollment CoC means the
    # client is not new.
    it 'does not count a client as new when they have an earlier active PATH enrollment in another CoC' do
      create_path_enrollment(
        client: client,
        entry_date: Date.new(2025, 9, 1),
        contact_date: Date.new(2025, 10, 15),
        enrollment_coc: 'MA-502',
      )
      create_path_enrollment(client: client, entry_date: Date.new(2025, 11, 1), contact_date: Date.new(2025, 12, 1))
      build_service_history

      question_for(report).run_question!

      expect(client_row.first_date_in_program).to eq(Date.new(2025, 11, 1))
      expect(client_row.new_client).to be(false)
    end

    # Open during the report range but with no contact, PATH status or exit in it
    it 'counts a client as new when their only earlier PATH enrollment was not active in the report range' do
      create_enrollment(
        client: client,
        project: path_project,
        entry_date: Date.new(2025, 6, 1),
        ClientEnrolledInPATH: 0,
        DateOfPATHStatus: nil,
        DateOfEngagement: nil,
        enrollment_coc: 'MA-502',
      )
      create_path_enrollment(client: client, entry_date: Date.new(2025, 11, 1), contact_date: Date.new(2025, 12, 1))
      build_service_history

      question_for(report).run_question!

      expect(client_row.first_date_in_program).to eq(Date.new(2025, 11, 1))
      expect(client_row.new_client).to be(true)
    end
  end

  # Pins what the report derives from one enrollment's activity: which date ranges make a stay
  # active, the contact dates, the services and referrals jsonb, and the CMH flags. Some checks use
  # the report range alone and others the report range clipped to the stay, so the dates below sit
  # before entry or after exit, inside the report range, where the two ranges differ.
  describe 'enrollment activity' do
    let(:client) { create_client_with_warehouse_link }
    let(:report) { new_report }
    let(:entry_date) { Date.new(2025, 11, 1) }
    let(:before_entry) { Date.new(2025, 10, 15) }

    def client_row
      path_clients(report).find_by(destination_client_id: client.destination_client.id)
    end

    # A stay that starts after the report start, with no exit, engagement or PATH status, so only
    # the activity an example adds can make it active
    def create_inactive_stay(**enrollment_options)
      create_enrollment(
        client: client,
        project: path_project,
        entry_date: entry_date,
        ClientEnrolledInPATH: 0,
        DateOfPATHStatus: nil,
        DateOfEngagement: nil,
        **enrollment_options,
      )
    end

    def create_current_living_situation(enrollment:, date:)
      create(
        :hud_current_living_situation,
        data_source_id: data_source.id,
        EnrollmentID: enrollment.EnrollmentID,
        PersonalID: enrollment.PersonalID,
        InformationDate: date,
      )
    end

    def create_path_record(enrollment:, date:, record_type:, type_provided:, referral_outcome: nil)
      create(
        :hud_service,
        data_source_id: data_source.id,
        EnrollmentID: enrollment.EnrollmentID,
        PersonalID: enrollment.PersonalID,
        DateProvided: date,
        RecordType: util.record_type(record_type, true),
        TypeProvided: type_provided,
        ReferralOutcome: referral_outcome,
      )
    end

    def create_path_service(enrollment:, date:, type_provided: 1)
      create_path_record(enrollment: enrollment, date: date, record_type: 'PATH Service', type_provided: type_provided)
    end

    def create_path_referral(enrollment:, date:, type_provided:, referral_outcome:)
      create_path_record(
        enrollment: enrollment,
        date: date,
        record_type: 'PATH Referral',
        type_provided: type_provided,
        referral_outcome: referral_outcome,
      )
    end

    def run_report
      build_service_history
      question_for(report).run_question!
    end

    describe 'which dates make a stay active' do
      it 'reports a stay whose only activity is a Current Living Situation before entry, inside the report range' do
        enrollment = create_inactive_stay
        create_current_living_situation(enrollment: enrollment, date: before_entry)

        run_report

        expect(client_row).to be_present
      end

      it 'reports a stay whose only activity is a PATH service before entry, inside the report range' do
        enrollment = create_inactive_stay
        create_path_service(enrollment: enrollment, date: before_entry)

        run_report

        expect(client_row).to be_present
      end

      it 'does not report a stay whose only activity is an engagement date before entry, inside the report range' do
        create_inactive_stay(DateOfEngagement: before_entry)

        run_report

        expect(client_row).to be_nil
      end
    end

    describe 'row values' do
      let(:exit_date) { Date.new(2026, 3, 1) }
      let(:after_exit) { Date.new(2026, 4, 1) }
      let(:enrollment) do
        create_enrollment(
          client: client,
          project: path_project,
          entry_date: entry_date,
          exit_date: exit_date,
          ClientEnrolledInPATH: 1,
          DateOfPATHStatus: entry_date,
          DateOfEngagement: Date.new(2025, 12, 1),
        )
      end

      it 'clips contacts to the stay, keeps CLS duplicates, and adds each other date once' do
        create_current_living_situation(enrollment: enrollment, date: before_entry)
        2.times { create_current_living_situation(enrollment: enrollment, date: Date.new(2025, 12, 1)) }
        create_current_living_situation(enrollment: enrollment, date: after_exit)
        # Same day as the CLS records: not added again
        create_path_service(enrollment: enrollment, date: Date.new(2025, 12, 1))
        # Two services on one day count once
        2.times { create_path_service(enrollment: enrollment, date: Date.new(2026, 1, 10)) }
        create_path_service(enrollment: enrollment, date: after_exit)

        run_report

        expected_contacts = [
          entry_date, # PATH status date
          Date.new(2025, 12, 1),
          Date.new(2025, 12, 1),
          Date.new(2026, 1, 10),
        ]
        expect(client_row.contacts).to match_array(expected_contacts)
      end

      it 'stores services and referrals in the report range by ISO date, duplicates included' do
        create_path_service(enrollment: enrollment, date: before_entry, type_provided: 2)
        2.times { create_path_service(enrollment: enrollment, date: Date.new(2026, 1, 10)) }
        create_path_service(enrollment: enrollment, date: after_exit, type_provided: 3)
        create_path_referral(enrollment: enrollment, date: Date.new(2025, 12, 1), type_provided: 1, referral_outcome: 2)
        create_path_referral(enrollment: enrollment, date: Date.new(2025, 12, 1), type_provided: 2, referral_outcome: 1)

        run_report

        expected_services = {
          '2025-10-15' => [2],
          '2026-01-10' => [1, 1],
          '2026-04-01' => [3],
        }
        expected_referrals = {
          '2025-12-01' => contain_exactly([1, 2], [2, 1]),
        }
        expect(client_row.services).to eq(expected_services)
        expect(client_row.referrals).to match(expected_referrals)
      end

      it 'flags a community mental health service' do
        create_path_service(enrollment: enrollment, date: Date.new(2026, 1, 10), type_provided: 4)

        run_report

        expect(client_row.cmh_service_provided).to be(true)
      end

      it 'flags a community mental health referral that was attained' do
        create_path_referral(enrollment: enrollment, date: Date.new(2026, 1, 10), type_provided: 1, referral_outcome: 1)

        run_report

        expect(client_row.cmh_referral_provided_and_attained).to be(true)
      end

      it 'does not flag a community mental health referral that was not attained' do
        create_path_referral(enrollment: enrollment, date: Date.new(2026, 1, 10), type_provided: 1, referral_outcome: 2)

        run_report

        expect(client_row.cmh_referral_provided_and_attained).to be(false)
      end
    end
  end

  # Seam: the report looks up the client's latest active PATH enrollment more than once. These
  # examples change the client's enrollments right after the first lookup, as an import running
  # alongside the report would.
  describe "when the client's enrollments change during the report run" do
    let!(:client) { create_path_client }
    let(:destination_id) { client.destination_client.id }
    let(:first_enrollment) { GrdaWarehouse::Hud::Enrollment.find_by!(PersonalID: client.PersonalID, data_source_id: data_source.id) }
    let(:report) { new_report }
    let(:question) { question_for(report) }

    before { build_service_history }

    # Returns a hash that records whether the change ran
    def after_first_enrollment_lookup(&change)
      state = { changed: false }
      allow(question).to receive(:last_active_enrollment).and_wrap_original do |original, report_client|
        enrollment = original.call(report_client)
        if report_client.id == destination_id && !state[:changed]
          change.call
          state[:changed] = true
        end
        enrollment
      end
      state
    end

    def client_row
      path_clients(report).find_by(destination_client_id: destination_id)
    end

    def expected_contacts_for(enrollment, contact_date:)
      [enrollment.EntryDate, contact_date]
    end

    it 'finishes without error when the enrollment it chose is deleted mid-run' do
      expected_contacts = expected_contacts_for(first_enrollment, contact_date: Date.new(2025, 12, 1))
      state = after_first_enrollment_lookup do
        # The importer soft-deletes rows missing from an export with update_all
        GrdaWarehouse::Hud::Enrollment.where(id: first_enrollment.id).update_all(DateDeleted: Time.current)
      end

      expect { question.run_question! }.not_to raise_error

      expect(state[:changed]).to be(true)
      # The enrollment was read before the delete, so the row describes that one enrollment
      expect(client_row).to be_present
      expect(client_row.first_date_in_program).to eq(first_enrollment.EntryDate)
      expect(client_row.contacts).to match_array(expected_contacts)
    end

    it 'describes one enrollment when a later enrollment appears mid-run' do
      later_contact_date = Date.new(2026, 3, 15)
      later_entry_date = Date.new(2026, 3, 1)
      expected_contacts_by_entry_date = {
        first_enrollment.EntryDate => expected_contacts_for(first_enrollment, contact_date: Date.new(2025, 12, 1)),
        later_entry_date => [later_entry_date, later_contact_date],
      }
      state = after_first_enrollment_lookup do
        create_path_enrollment(client: client, entry_date: later_entry_date, contact_date: later_contact_date)
      end

      question.run_question!

      expect(state[:changed]).to be(true)
      described_entry_date = client_row.first_date_in_program
      expect(expected_contacts_by_entry_date.keys).to include(described_entry_date)
      expect(client_row.contacts).to match_array(expected_contacts_by_entry_date[described_entry_date])
    end

    it 'describes the latest active enrollment when nothing changes mid-run' do
      question.run_question!

      expect(client_row.first_date_in_program).to eq(first_enrollment.EntryDate)
      expected_contacts = expected_contacts_for(first_enrollment, contact_date: Date.new(2025, 12, 1))
      expect(client_row.contacts).to match_array(expected_contacts)
    end
  end
end
