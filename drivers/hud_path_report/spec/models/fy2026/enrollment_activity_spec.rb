###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Unit-level twin of the 'enrollment activity' examples in add_clients_spec.rb. Instances are built
# through the constructor from an unsaved enrollment and in-memory rows, so nothing is read from the
# database.
RSpec.describe HudPathReport::Generators::Fy2026::EnrollmentActivity, type: :model do
  let(:report_range) { Date.new(2025, 10, 1)..Date.new(2026, 9, 30) }
  let(:entry_date) { Date.new(2025, 11, 1) }
  let(:before_entry) { Date.new(2025, 10, 15) }
  let(:exit_date) { Date.new(2026, 3, 1) }
  let(:after_exit) { Date.new(2026, 4, 1) }
  let(:util) { HudHelper.util }
  let(:path_service_type) { util.record_type('PATH Service', true) }
  let(:path_referral_type) { util.record_type('PATH Referral', true) }

  # A stay that starts after the report start, with no exit, engagement or PATH status unless given
  def build_enrollment(exit_date: nil, **attributes)
    enrollment = GrdaWarehouse::Hud::Enrollment.new(
      EntryDate: entry_date,
      ClientEnrolledInPATH: 0,
      DateOfPATHStatus: nil,
      DateOfEngagement: nil,
      **attributes,
    )
    enrollment.exit = GrdaWarehouse::Hud::Exit.new(ExitDate: exit_date) if exit_date
    enrollment
  end

  def service(date, type_provided: 1)
    described_class::ServiceRow.new(
      record_type: path_service_type,
      date_provided: date,
      type_provided: type_provided,
      referral_outcome: nil,
    )
  end

  def referral(date, type_provided:, referral_outcome:)
    described_class::ServiceRow.new(
      record_type: path_referral_type,
      date_provided: date,
      type_provided: type_provided,
      referral_outcome: referral_outcome,
    )
  end

  def activity(enrollment, cls_dates: [], service_rows: [])
    described_class.new(
      enrollment: enrollment,
      report_range: report_range,
      cls_dates: cls_dates,
      service_rows: service_rows,
    )
  end

  describe '#active?' do
    it 'is false with no activity' do
      expect(activity(build_enrollment)).not_to be_active
    end

    it 'is true with a Current Living Situation before entry, inside the report range' do
      expect(activity(build_enrollment, cls_dates: [before_entry])).to be_active
    end

    it 'is true with a PATH service before entry, inside the report range' do
      expect(activity(build_enrollment, service_rows: [service(before_entry)])).to be_active
    end

    it 'is false with only a referral' do
      rows = [referral(before_entry, type_provided: 1, referral_outcome: 1)]

      expect(activity(build_enrollment, service_rows: rows)).not_to be_active
    end

    it 'is false with an engagement date before entry, inside the report range' do
      expect(activity(build_enrollment(DateOfEngagement: before_entry))).not_to be_active
    end

    it 'is true with an engagement date in the stay' do
      expect(activity(build_enrollment(DateOfEngagement: Date.new(2025, 12, 1)))).to be_active
    end

    it 'is false with a PATH status date before entry, inside the report range' do
      enrollment = build_enrollment(ClientEnrolledInPATH: 1, DateOfPATHStatus: before_entry)

      expect(activity(enrollment)).not_to be_active
    end

    it 'is true with a PATH status date in the stay when enrolled in PATH' do
      enrollment = build_enrollment(ClientEnrolledInPATH: 1, DateOfPATHStatus: entry_date)

      expect(activity(enrollment)).to be_active
    end

    it 'is false with a PATH status date in the stay when not enrolled in PATH' do
      enrollment = build_enrollment(ClientEnrolledInPATH: 0, DateOfPATHStatus: entry_date)

      expect(activity(enrollment)).not_to be_active
    end

    it 'is true with an exit in the report range' do
      expect(activity(build_enrollment(exit_date: exit_date))).to be_active
    end

    it 'is false with an exit after the report range' do
      expect(activity(build_enrollment(exit_date: Date.new(2026, 10, 15)))).not_to be_active
    end
  end

  describe '#contact_dates' do
    let(:enrollment) do
      build_enrollment(
        exit_date: exit_date,
        ClientEnrolledInPATH: 1,
        DateOfPATHStatus: entry_date,
        DateOfEngagement: Date.new(2025, 12, 1),
      )
    end

    it 'clips to the stay, keeps CLS duplicates, and adds each other date once' do
      cls_dates = [before_entry, Date.new(2025, 12, 1), Date.new(2025, 12, 1), after_exit]
      service_rows = [
        service(Date.new(2025, 12, 1)),
        service(Date.new(2026, 1, 10)),
        service(Date.new(2026, 1, 10)),
        service(after_exit),
      ]

      contacts = activity(enrollment, cls_dates: cls_dates, service_rows: service_rows).contact_dates

      expected_contacts = [
        entry_date, # PATH status date
        Date.new(2025, 12, 1),
        Date.new(2025, 12, 1),
        Date.new(2026, 1, 10),
      ]
      expect(contacts).to match_array(expected_contacts)
    end

    it 'adds the engagement and PATH status dates once when they fall on the same day' do
      enrollment = build_enrollment(
        ClientEnrolledInPATH: 1,
        DateOfPATHStatus: Date.new(2025, 12, 1),
        DateOfEngagement: Date.new(2025, 12, 1),
      )

      expect(activity(enrollment).contact_dates).to eq([Date.new(2025, 12, 1)])
    end

    it 'leaves out the PATH status date when not enrolled in PATH' do
      enrollment = build_enrollment(ClientEnrolledInPATH: 0, DateOfPATHStatus: entry_date)

      expect(activity(enrollment).contact_dates).to be_empty
    end

    it 'leaves out referral dates' do
      rows = [referral(Date.new(2025, 12, 1), type_provided: 1, referral_outcome: 1)]

      expect(activity(build_enrollment, service_rows: rows).contact_dates).to be_empty
    end
  end

  describe 'services and referrals by date' do
    let(:service_rows) do
      [
        service(before_entry, type_provided: 2),
        service(Date.new(2026, 1, 10)),
        service(Date.new(2026, 1, 10)),
        service(after_exit, type_provided: 3),
        referral(Date.new(2025, 12, 1), type_provided: 1, referral_outcome: 2),
        referral(Date.new(2025, 12, 1), type_provided: 2, referral_outcome: 1),
      ]
    end
    let(:subject_activity) { activity(build_enrollment(exit_date: exit_date), service_rows: service_rows) }

    it 'groups services by ISO date, duplicates included' do
      expected_services = {
        '2025-10-15' => [2],
        '2026-01-10' => [1, 1],
        '2026-04-01' => [3],
      }

      expect(subject_activity.services_by_date).to eq(expected_services)
    end

    it 'groups referrals by ISO date as [type, outcome] pairs' do
      expected_referrals = {
        '2025-12-01' => [[1, 2], [2, 1]],
      }

      expect(subject_activity.referrals_by_date).to eq(expected_referrals)
    end
  end

  describe 'community mental health flags' do
    it 'flags a type 4 PATH service' do
      rows = [service(Date.new(2026, 1, 10), type_provided: 4)]

      expect(activity(build_enrollment, service_rows: rows)).to be_cmh_service_provided
    end

    it 'does not flag a type 4 referral as a service' do
      rows = [referral(Date.new(2026, 1, 10), type_provided: 4, referral_outcome: 1)]

      expect(activity(build_enrollment, service_rows: rows)).not_to be_cmh_service_provided
    end

    it 'flags a type 1 referral with outcome 1' do
      rows = [referral(Date.new(2026, 1, 10), type_provided: 1, referral_outcome: 1)]

      expect(activity(build_enrollment, service_rows: rows)).to be_cmh_referral_provided_and_attained
    end

    it 'does not flag a type 1 referral with outcome 2' do
      rows = [referral(Date.new(2026, 1, 10), type_provided: 1, referral_outcome: 2)]

      expect(activity(build_enrollment, service_rows: rows)).not_to be_cmh_referral_provided_and_attained
    end
  end
end
