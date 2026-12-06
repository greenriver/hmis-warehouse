###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Reporting::Return, type: :model do
  let(:instance) { described_class.new }
  let(:es_project_type) { HudHelper.util.project_type_number('ES - Night-by-Night') }

  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:organization) { create(:hud_organization, data_source: data_source) }
  let!(:project) do
    create(
      :hud_project,
      data_source: data_source,
      OrganizationID: organization.OrganizationID,
      ProjectType: es_project_type,
    )
  end

  let(:client_a) { create(:grda_warehouse_hud_client, data_source: data_source) }
  let(:client_b) { create(:grda_warehouse_hud_client, data_source: data_source) }

  before do
    Reporting::Return.delete_all
    GrdaWarehouse::Config.invalidate_cache
    GrdaWarehouse::Config.first_or_create.update!(dashboard_lookback: Date.new(2024, 1, 1))
    GrdaWarehouse::Config.invalidate_cache
    instance.setup_notifier('ReportingSetupJob')
  end

  after { GrdaWarehouse::Config.invalidate_cache }

  def create_enrollment(client:, first_date:)
    create(
      :grda_warehouse_service_history,
      client: client,
      data_source: data_source,
      project_id: project.ProjectID,
      organization_id: organization.OrganizationID,
      project_name: project.ProjectName,
      project_type: es_project_type,
      record_type: 'entry',
      first_date_in_program: first_date,
      date: first_date,
      last_date_in_program: nil,
    )
  end

  def create_services(enrollment:, dates:)
    dates.each do |date|
      create(
        :service_history_service,
        service_history_enrollment_id: enrollment.id,
        client_id: enrollment.client_id,
        date: date,
        record_type: 'service',
        project_type: es_project_type,
        homeless: true,
        literally_homeless: true,
      )
    end
  end

  def date_range(first, last)
    (Date.parse(first)..Date.parse(last)).to_a
  end

  def run_stays(client_ids:, expected_enrollment_count:)
    allow(instance).to receive(:client_ids).and_return(client_ids)
    # Guard against vacuous passes: the composite project/organization joins must line up
    expect(instance.enrollment_data(client_ids).count).to eq(expected_enrollment_count)
    instance.stays
  end

  def rows_for(client)
    Reporting::Return.where(client_id: client.id).order(:start_date)
  end

  describe '#stays' do
    context 'with two clients in one batch, one contiguous stay each' do
      let!(:enrollment_a) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 1)) }
      let!(:enrollment_b) { create_enrollment(client: client_b, first_date: Date.new(2025, 6, 10)) }

      before do
        create_services(enrollment: enrollment_a, dates: date_range('2025-03-01', '2025-03-05'))
        create_services(enrollment: enrollment_b, dates: date_range('2025-06-10', '2025-06-12'))
        run_stays(client_ids: [client_a.id, client_b.id], expected_enrollment_count: 2)
      end

      it 'writes the stay for each client, including the first client in the batch' do
        expect(rows_for(client_a).count).to eq(1)
        expect(rows_for(client_b).count).to eq(1)
      end

      it "gives each stay its own client's dates and length" do
        stay_a = rows_for(client_a).first
        stay_b = rows_for(client_b).first

        expect(stay_a).to have_attributes(
          start_date: Date.new(2025, 3, 1),
          end_date: Date.new(2025, 3, 5),
          length_of_stay: 5,
        )
        # The second client must not inherit the first client's start date
        expect(stay_b).to have_attributes(
          start_date: Date.new(2025, 6, 10),
          end_date: Date.new(2025, 6, 12),
          length_of_stay: 3,
        )
      end
    end

    context 'with one enrollment that has a gap of more than one day' do
      let!(:enrollment_a) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 1)) }
      let!(:enrollment_b) { create_enrollment(client: client_b, first_date: Date.new(2025, 6, 10)) }

      before do
        create_services(
          enrollment: enrollment_a,
          dates: date_range('2025-03-01', '2025-03-03') + date_range('2025-04-01', '2025-04-02'),
        )
        # A later client in the batch, so client A isn't saved by the after-loop push
        create_services(enrollment: enrollment_b, dates: date_range('2025-06-10', '2025-06-10'))
        run_stays(client_ids: [client_a.id, client_b.id], expected_enrollment_count: 2)
      end

      it 'writes both segments, including the later one' do
        segments = rows_for(client_a).pluck(:start_date, :end_date, :length_of_stay)

        expect(segments).to eq(
          [
            [Date.new(2025, 3, 1), Date.new(2025, 3, 3), 3],
            [Date.new(2025, 4, 1), Date.new(2025, 4, 2), 2],
          ],
        )
      end
    end

    context 'with one client and two enrollments' do
      let!(:first_enrollment) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 1)) }
      let!(:second_enrollment) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 4)) }

      before do
        create_services(enrollment: first_enrollment, dates: date_range('2025-03-01', '2025-03-03'))
        create_services(enrollment: second_enrollment, dates: date_range('2025-03-04', '2025-03-06'))
        run_stays(client_ids: [client_a.id], expected_enrollment_count: 2)
      end

      it 'writes a stay for each enrollment' do
        rows = rows_for(client_a).pluck(:service_history_enrollment_id, :start_date, :end_date)

        expect(rows).to eq(
          [
            [first_enrollment.id, Date.new(2025, 3, 1), Date.new(2025, 3, 3)],
            [second_enrollment.id, Date.new(2025, 3, 4), Date.new(2025, 3, 6)],
          ],
        )
      end
    end

    context 'when a stay is finished because the client changed' do
      let!(:enrollment_a) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 1)) }
      let!(:enrollment_b) { create_enrollment(client: client_b, first_date: Date.new(2025, 6, 10)) }

      before do
        allow_any_instance_of(GrdaWarehouse::Hud::Client).to receive(:race_string) do |_client, destination_id:, **|
          "race-#{destination_id}"
        end
        create_services(enrollment: enrollment_a, dates: date_range('2025-03-01', '2025-03-02'))
        create_services(enrollment: enrollment_b, dates: date_range('2025-06-10', '2025-06-11'))
        run_stays(client_ids: [client_a.id, client_b.id], expected_enrollment_count: 2)
      end

      it "computes race for the finished stay's client" do
        rows = Reporting::Return.pluck(:client_id, :race)

        expect(rows).to contain_exactly(
          [client_a.id, "race-#{client_a.id}"],
          [client_b.id, "race-#{client_b.id}"],
        )
      end
    end

    context 'when a batch has enrollments but no service rows in the lookback window' do
      let!(:enrollment_a) { create_enrollment(client: client_a, first_date: Date.new(2025, 3, 1)) }

      before do
        create_services(enrollment: enrollment_a, dates: date_range('2025-03-01', '2025-03-02'))
        # enrollment_data finds the enrollment, but service_data returns nothing
        allow(instance).to receive(:service_data).and_return(GrdaWarehouse::ServiceHistoryService.none)
        Reporting::Return.create!(
          client_id: client_a.id,
          service_history_enrollment_id: enrollment_a.id,
          record_type: 'service',
          first_date_in_program: Date.new(2020, 1, 1),
          start_date: Date.new(2020, 1, 1),
        )
      end

      it 'does not raise and removes stale rows for those clients' do
        expect { run_stays(client_ids: [client_a.id], expected_enrollment_count: 1) }.not_to raise_error
        expect(Reporting::Return.where(client_id: client_a.id)).to be_empty
      end
    end

    context 'when a batch has no enrollments in the lookback window' do
      before do
        # A row from an earlier run whose enrollment no longer exists
        Reporting::Return.create!(
          client_id: client_a.id,
          service_history_enrollment_id: 0,
          record_type: 'service',
          first_date_in_program: Date.new(2025, 8, 15),
          start_date: Date.new(2025, 8, 15),
        )
      end

      it 'removes stale rows for those clients' do
        run_stays(client_ids: [client_a.id], expected_enrollment_count: 0)

        expect(Reporting::Return.where(client_id: client_a.id)).to be_empty
      end
    end
  end

  describe '#populate!' do
    context 'when no housed client has enrollments in the lookback window' do
      before do
        allow(instance).to receive(:client_ids).and_return([client_a.id])
        # A row from an earlier run whose enrollment no longer exists
        Reporting::Return.create!(
          client_id: client_a.id,
          service_history_enrollment_id: 0,
          record_type: 'service',
          first_date_in_program: Date.new(2025, 8, 15),
          start_date: Date.new(2025, 8, 15),
        )
      end

      it 'removes stale rows' do
        expect(instance.enrollment_data([client_a.id])).not_to exist

        instance.populate!

        expect(Reporting::Return.where(client_id: client_a.id)).to be_empty
      end
    end
  end
end
