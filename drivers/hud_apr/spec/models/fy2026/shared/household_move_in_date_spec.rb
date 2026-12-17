###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# A member's move-in date comes from their own household's head of household. Rebuilding service
# history replaces row ids, so it must not change which head of household supplies the date.
RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionTwentyTwo, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:psh) { HudHelper.util('2026').project_type_number_from_code(:psh).first }
  let!(:project) { create_project(project_type: psh) }
  let!(:head) { create_client_with_warehouse_link }
  let(:other_data_source) { create(:source_data_source) }
  let(:date_to_street) { Date.new(2025, 9, 1) }

  def rebuild(enrollment)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(enrollment.id).create_service_history!(true)
  end

  def build_all_service_history
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  # A new report, generator and question each time: the question memoizes its lookups
  def run_question_22(project_ids: [project.id])
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: Date.new(2025, 10, 1),
      end: Date.new(2026, 9, 30),
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: project_ids)
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 22'],
    )
    report.update!(question_names: ['Question 22'], started_at: Time.current)
    generator = HudApr::Generators::Apr::Fy2026::Generator.new(report)
    described_class.new(generator, report).run_question!
    report
  end

  def apr_clients_for(source_client, project_ids: [project.id])
    report = run_question_22(project_ids: project_ids)
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id, client_id: source_client.id)
  end

  def q22e_summary(report, cell)
    report.answer(question: 'Q22e', cell: cell).summary
  end

  def time_to_move_in_for(source_client, project_ids: [project.id])
    apr_clients_for(source_client, project_ids: project_ids).pluck(:approximate_time_to_move_in)
  end

  context 'when a head of household heads three households and only the latest has no move-in date' do
    let!(:first_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', move_in_date: Date.new(2026, 3, 1))
    end
    let!(:second_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 11, 10), household_id: 'H2', move_in_date: Date.new(2026, 4, 1))
    end
    let!(:latest_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 12, 1), household_id: 'H3', date_to_street_essh: date_to_street)
    end

    before { build_all_service_history }

    it 'uses the same move-in date after each of their enrollments is rebuilt' do
      results = [time_to_move_in_for(head)]
      [first_enrollment, second_enrollment, latest_enrollment].each do |enrollment|
        rebuild(enrollment)
        results << time_to_move_in_for(head)
      end

      # No move-in date on the latest enrollment, so the days run to its own entry date
      expect(results).to eq([[(latest_enrollment.EntryDate - date_to_street).to_i]] * 4)
    end
  end

  context 'when a head of household heads two households and a member belongs to the second' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:first_head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1')
    end
    let!(:second_head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 20), household_id: 'H2')
    end
    let!(:member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 12, 1), household_id: 'H2', relationship_to_ho_h: 3, date_to_street_essh: date_to_street)
    end

    before do
      build_all_service_history
      # The heads' move-in dates arrive after the member's service history was built, so only the
      # heads' rows are rebuilt and the member's has none of its own
      first_head_enrollment.update_columns(MoveInDate: Date.new(2026, 3, 1))
      second_head_enrollment.update_columns(MoveInDate: Date.new(2026, 4, 1))
      rebuild(first_head_enrollment)
      rebuild(second_head_enrollment)
    end

    it 'gives the member the move-in date of their own head of household' do
      expect(time_to_move_in_for(member)).to eq([(Date.new(2026, 4, 1) - date_to_street).to_i])
    end
  end

  context 'when a head of household with the same PersonalID is in another data source' do
    let!(:other_project) { in_data_source(other_data_source) { create_project(project_type: psh) } }
    let!(:other_head) { in_data_source(other_data_source) { create_client_with_warehouse_link(uid: head.PersonalID) } }
    let!(:other_enrollment) do
      in_data_source(other_data_source) do
        create_enrollment(client: other_head, project: other_project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', move_in_date: Date.new(2026, 4, 1))
      end
    end
    let!(:enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 12, 1), household_id: 'H1', date_to_street_essh: date_to_street)
    end

    before { build_all_service_history }

    it 'ignores the other data source\'s move-in date' do
      expect(time_to_move_in_for(head, project_ids: [project.id, other_project.id])).to eq([(enrollment.EntryDate - date_to_street).to_i])
    end
  end

  context 'when the same person has two head of household rows in one household and only the higher id has a move-in date' do
    let!(:undated_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', date_to_street_essh: date_to_street)
    end
    let!(:dated_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', move_in_date: Date.new(2026, 3, 1))
    end

    before { build_all_service_history }

    it 'uses the lower id, so the head of household has no move-in date' do
      clients = apr_clients_for(head)
      # With no move-in date, the days run to the entry date
      expect(clients.pluck(:adjusted_move_in_date, :approximate_time_to_move_in)).to eq([[nil, (undated_enrollment.EntryDate - date_to_street).to_i]])
    end
  end

  context 'when the same person has two head of household rows in one household and only the lower id has a move-in date' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:dated_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1')
    end
    let!(:undated_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1')
    end
    let!(:member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', relationship_to_ho_h: 3, date_to_street_essh: date_to_street)
    end

    before do
      build_all_service_history
      # The move-in date arrives after the member's service history was built, so the member's row
      # has none of its own and must inherit it
      dated_enrollment.update_columns(MoveInDate: Date.new(2026, 3, 1))
      rebuild(dated_enrollment)
    end

    it 'gives the member the move-in date the head of household is housed under' do
      expect(apr_clients_for(head).pluck(:adjusted_move_in_date)).to eq([Date.new(2026, 3, 1)])
      expect(apr_clients_for(member).pluck(:adjusted_move_in_date, :approximate_time_to_move_in)).to eq([[Date.new(2026, 3, 1), (Date.new(2026, 3, 1) - date_to_street).to_i]])
    end
  end

  context 'when a household member exits before the head of household moves in' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 15), household_id: 'H1', move_in_date: Date.new(2026, 3, 1))
    end
    let!(:exited_member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 10, 15), exit_date: Date.new(2025, 12, 1), household_id: 'H1', relationship_to_ho_h: 3, date_to_street_essh: date_to_street)
    end

    before { build_all_service_history }

    it 'does not give the exited member the head\'s move-in date' do
      expect(time_to_move_in_for(member)).to eq([(exited_member_enrollment.EntryDate - date_to_street).to_i])
    end
  end

  context 'when a member has a move-in date before their entry date' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 1), household_id: 'H1', move_in_date: Date.new(2025, 11, 1))
    end
    let!(:member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 10, 1), household_id: 'H1', relationship_to_ho_h: 3, date_to_street_essh: date_to_street, move_in_date: Date.new(2025, 9, 15))
    end

    before { build_all_service_history }

    it 'disregards the member\'s date and uses the date of their head of household' do
      expect(time_to_move_in_for(member)).to eq([(Date.new(2025, 11, 1) - date_to_street).to_i])
    end

    it 'places the member in the Q22e bucket for the head\'s move-in date' do
      report = run_question_22

      # Member: 2025-09-01 to 2025-11-01 is 61 days. The head has no date homelessness started,
      # so counts as data not collected.
      expect(
        {
          '8 to 14 days' => q22e_summary(report, 'B3'),
          '61 to 90 days' => q22e_summary(report, 'B7'),
          'Total (persons moved into housing)' => q22e_summary(report, 'B12'),
          'Data not collected' => q22e_summary(report, 'B14'),
          'Total persons' => q22e_summary(report, 'B15'),
        },
      ).to eq(
        {
          '8 to 14 days' => 0,
          '61 to 90 days' => 1,
          'Total (persons moved into housing)' => 1,
          'Data not collected' => 1,
          'Total persons' => 2,
        },
      )
    end
  end

  context 'when a member\'s own move-in date is after the report end' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 1), household_id: 'H1', move_in_date: Date.new(2025, 11, 1))
    end
    let!(:member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 10, 1), household_id: 'H1', relationship_to_ho_h: 3, date_to_street_essh: date_to_street, move_in_date: Date.new(2026, 10, 15))
    end

    before { build_all_service_history }

    it 'disregards the member\'s date and uses the date of their head of household' do
      expect(time_to_move_in_for(member)).to eq([(Date.new(2025, 11, 1) - date_to_street).to_i])
    end
  end

  context 'when a member joins after the household is housed and carries the head\'s move-in date' do
    let!(:member) { create_client_with_warehouse_link }
    let!(:head_enrollment) do
      create_enrollment(client: head, project: project, entry_date: Date.new(2025, 10, 1), household_id: 'H1', move_in_date: Date.new(2025, 11, 1))
    end
    let!(:member_enrollment) do
      create_enrollment(client: member, project: project, entry_date: Date.new(2025, 12, 1), household_id: 'H1', relationship_to_ho_h: 3, date_to_street_essh: date_to_street, move_in_date: Date.new(2025, 11, 1))
    end

    before { build_all_service_history }

    it 'counts the days to the member\'s own entry date' do
      expect(time_to_move_in_for(member)).to eq([(Date.new(2025, 12, 1) - date_to_street).to_i])
    end
  end
end
