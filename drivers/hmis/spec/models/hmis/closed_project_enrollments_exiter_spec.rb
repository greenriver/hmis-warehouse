###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::ClosedProjectEnrollmentsExiter, type: :model do
  let!(:ds1) { create(:hmis_data_source) }
  let!(:u1) { create :hmis_hud_user, data_source: ds1 }
  let!(:o1) { create :hmis_hud_organization, data_source: ds1, user: u1 }
  let(:end_date) { Date.current - 1.month }
  let(:entry_date) { end_date - 3.months }
  let(:project_type) { 1 } # Emergency Shelter (Entry/Exit), doesn't allow same-day exits
  let!(:p1) { create :hmis_hud_project, data_source: ds1, organization: o1, user: u1, project_type: project_type, operating_end_date: end_date }
  let!(:acting_user) { create(:hmis_user, data_source: ds1) }

  def create_household(project: p1, entry_dates: [entry_date])
    household_id = Hmis::Hud::Base.generate_uuid
    entry_dates.each_with_index.map do |date, i|
      create :hmis_hud_enrollment, data_source: ds1, project: project, user: u1, household_id: household_id, relationship_to_hoh: i.zero? ? 1 : 2, entry_date: date
    end
  end

  def run_exiter
    described_class.call(project: p1, acting_user: acting_user)
  end

  def expect_skipped(result, enrollments, reason)
    expected = Array.wrap(enrollments).map do |enrollment|
      { enrollment_id: enrollment.id, client_id: enrollment.client.id, reason: described_class::SKIP_REASONS.fetch(reason) }
    end
    expect(result.skipped_enrollments.map(&:to_h)).to include(*expected)
  end

  it 'exits every open household on the project end date, attributed to the acting user' do
    hh1 = create_household(entry_dates: [entry_date, entry_date + 1.day])
    hh2 = create_household

    result = nil
    expect { result = run_exiter }.to change(Hmis::Hud::Exit, :count).by(3).
      and change(Hmis::Hud::CustomAssessment.exits, :count).by(3)

    expect(result.exited_household_ids).to contain_exactly(hh1.first.household_id, hh2.first.household_id)
    expect(result.exited_enrollment_count).to eq(3)
    expect(result.skipped_enrollments).to be_empty

    acting_hud_user_id = Hmis::Hud::User.from_user(acting_user).user_id
    (hh1 + hh2).each do |enrollment|
      expect(enrollment.reload.exit).to have_attributes(
        exit_date: end_date,
        destination: HudHelper.util.destination_no_exit_interview_completed,
        auto_exited: nil,
        user_id: acting_hud_user_id,
      )
    end
  end

  it 'leaves already-exited enrollments and other projects alone' do
    exited = create_household.first
    create :hmis_base_hud_exit, data_source: ds1, enrollment: exited, client: exited.client, exit_date: end_date - 1.week
    p2 = create :hmis_hud_project, data_source: ds1, organization: o1, user: u1
    other = create_household(project: p2).first

    result = nil
    expect { result = run_exiter }.not_to change(Hmis::Hud::Exit, :count)

    expect(result.exited_household_ids).to be_empty
    expect(exited.reload.exit.exit_date).to eq(end_date - 1.week)
    expect(other.reload.exit).to be_nil
  end

  it 'skips a household with an incomplete enrollment, listing only its complete enrollments' do
    hoh = create_household.first
    wip = create :hmis_hud_wip_enrollment, data_source: ds1, project: p1, user: u1, household_id: hoh.household_id, relationship_to_hoh: 2, entry_date: entry_date

    result = run_exiter

    expect(hoh.reload.exit).to be_nil
    expect_skipped(result, hoh, :incomplete_enrollment)
    expect(result.skipped_enrollments.map(&:enrollment_id)).not_to include(wip.id)
  end

  it 'skips a household with a member who entered after the end date, listing every member' do
    household = create_household(entry_dates: [entry_date, end_date + 1.day])

    result = run_exiter

    expect(household.map { |e| e.reload.exit }).to all(be_nil)
    expect(result.skipped_enrollments.size).to eq(2)
    expect_skipped(result, household, :entry_after_end_date)
  end

  it 'lists a skipped enrollment whose client was deleted with a nil client id' do
    household = create_household(entry_dates: [entry_date, end_date + 1.day])
    orphaned = household.second
    # Soft-delete only the client: destroy would cascade to its enrollments
    orphaned.client.update_column(:DateDeleted, Time.current)

    result = run_exiter

    expect(result.skipped_enrollments.map(&:to_h)).to contain_exactly(
      { enrollment_id: household.first.id, client_id: household.first.client.id, reason: described_class::SKIP_REASONS.fetch(:entry_after_end_date) },
      { enrollment_id: orphaned.id, client_id: nil, reason: described_class::SKIP_REASONS.fetch(:entry_after_end_date) },
    )
  end

  context 'when a member entered on the end date' do
    let!(:household) { create_household(entry_dates: [entry_date, end_date]) }

    it 'skips the household when the project does not allow same-day exits' do
      result = run_exiter

      expect(household.map { |e| e.reload.exit }).to all(be_nil)
      expect_skipped(result, household, :same_day_exit)
    end

    context 'in a project that allows same-day exits' do
      let(:project_type) { 6 } # Services Only

      it 'exits the household' do
        result = run_exiter

        expect(household.map { |e| e.reload.exit&.exit_date }).to all(eq(end_date))
        expect(result.skipped_enrollments).to be_empty
      end
    end
  end

  context 'with an active CE referral' do
    before { allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true) }

    let!(:household) { create_household(entry_dates: [entry_date, entry_date]) }

    it 'skips the household when a member is the source of the referral' do
      member = household.second
      create :hmis_ce_referral, data_source: ds1, project: p1, client: member.client, source_enrollment: member

      result = run_exiter

      expect(household.map { |e| e.reload.exit }).to all(be_nil)
      expect_skipped(result, household, :active_ce_referral)
    end

    it 'skips the household when a member is the target of the referral' do
      member = household.first
      create :hmis_ce_referral, data_source: ds1, project: p1, client: member.client, target_enrollment: member

      result = run_exiter

      expect(household.map { |e| e.reload.exit }).to all(be_nil)
      expect_skipped(result, household, :active_ce_referral)
    end

    it 'exits the household when the referral is not active' do
      member = household.first
      create :hmis_ce_referral, data_source: ds1, project: p1, client: member.client, source_enrollment: member, status: 'rejected'

      result = run_exiter

      expect(result.exited_household_ids).to eq([member.household_id])
    end
  end

  [nil, ''].each do |blank_household_id|
    it "skips an enrollment with HouseholdID #{blank_household_id.inspect} and exits the remaining households" do
      exitable = create_household.first
      missing = create_household.first
      missing.update_column(:HouseholdID, blank_household_id)

      result = run_exiter

      expect(exitable.reload.exit.exit_date).to eq(end_date)
      expect(missing.reload.exit).to be_nil
      expect(result.exited_household_ids).to eq([exitable.household_id])
      expect(result.skipped_enrollments.map(&:to_h)).to contain_exactly(
        { enrollment_id: missing.id, client_id: missing.client.id, reason: described_class::SKIP_REASONS.fetch(:missing_household_id) },
      )
    end
  end

  it 'exits the remaining households when another household is skipped' do
    exitable = create_household.first
    skipped = create_household(entry_dates: [end_date + 1.day]).first

    result = run_exiter

    expect(exitable.reload.exit.exit_date).to eq(end_date)
    expect(skipped.reload.exit).to be_nil
    expect(result.exited_household_ids).to eq([exitable.household_id])
  end

  it 'skips a household whose exit fails validation and exits the remaining households' do
    households = Array.new(3) { create_household.first }
    failing = households.second

    allow(Hmis::EnrollmentExitCreator).to receive(:call).and_call_original
    allow(Hmis::EnrollmentExitCreator).to receive(:call).with(hash_including(enrollment_id: failing.id)).and_raise(ActiveRecord::RecordInvalid)
    expect(Sentry).to receive(:capture_exception).with(an_instance_of(ActiveRecord::RecordInvalid))

    result = run_exiter

    expect(result.exited_household_ids).to contain_exactly(households.first.household_id, households.third.household_id)
    expect(result.exited_enrollment_count).to eq(2)
    expect_skipped(result, failing, :exit_failed)
    expect(failing.reload.exit).to be_nil
  end

  it 'raises AlreadyRunningError and exits nothing when another run holds the project lock' do
    create_household
    allow(GrdaWarehouseBase).to receive(:with_advisory_lock).and_return(false)

    expect { run_exiter }.to raise_error(described_class::AlreadyRunningError).and(not_change(Hmis::Hud::Exit, :count))
  end

  it 'raises when the project has no operating end date' do
    p1.update!(operating_end_date: nil)
    create_household

    expect { run_exiter }.to raise_error(ArgumentError).and(not_change(Hmis::Hud::Exit, :count))
  end

  it 'raises when the project end date is in the future' do
    p1.update!(operating_end_date: Date.current + 1.day)
    create_household

    expect { run_exiter }.to raise_error(ArgumentError).and(not_change(Hmis::Hud::Exit, :count))
  end
end
