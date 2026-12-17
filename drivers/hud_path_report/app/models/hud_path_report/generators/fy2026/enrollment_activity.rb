###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HudPathReport::Generators::Fy2026
  # Answers the PATH report's per-enrollment questions: is the stay active, and what are its
  # contacts, services, referrals and CMH flags? The enrollment's Current Living Situations and
  # PATH services and referrals in the report range are read once per table (CLS, Services), so
  # every value derived from a table comes from the same read of it. The two reads are separate
  # queries, not one snapshot.
  #
  # Some checks use the report range and others the report range clipped to the stay
  # (stay_window); the PATH report's output depends on keeping each check on its current range.
  class EnrollmentActivity
    ServiceRow = Data.define(:record_type, :date_provided, :type_provided, :referral_outcome)

    def self.for_enrollment(enrollment, report_range:)
      cls_dates = enrollment.current_living_situations.
        between(start_date: report_range.begin, end_date: report_range.end).
        pluck(:InformationDate)

      path_records = enrollment.services.path_service.
        or(enrollment.services.path_referral).
        between(start_date: report_range.begin, end_date: report_range.end)
      service_rows = path_records.
        pluck(:RecordType, :DateProvided, :TypeProvided, :ReferralOutcome).
        map do |record_type, date_provided, type_provided, referral_outcome|
          ServiceRow.new(
            record_type: record_type,
            date_provided: date_provided,
            type_provided: type_provided,
            referral_outcome: referral_outcome,
          )
        end

      new(
        enrollment: enrollment,
        report_range: report_range,
        cls_dates: cls_dates,
        service_rows: service_rows,
      )
    end

    # cls_dates and service_rows must already be limited to report_range
    def initialize(enrollment:, report_range:, cls_dates:, service_rows:)
      @enrollment = enrollment
      @report_range = report_range
      @cls_dates = cls_dates
      @service_rows = service_rows
    end

    # PATH "Active" (Method 2). CLS and PATH services count anywhere in the report range (they were
    # read for it), engagement and PATH status dates only within the stay window, and an exit date
    # in the report range.
    def active?
      return true if @cls_dates.any?
      return true if engagement_date_in_stay.present?
      return true if path_status_date_in_stay.present?
      return true if path_services.any?
      return true if @report_range.cover?(@enrollment.real_exit_date)

      false
    end

    # Contact dates within the stay window. CLS dates are not deduplicated; the engagement and PATH
    # status dates are added only when not already present; PATH service dates are deduplicated
    # among themselves and against everything already present.
    def contact_dates
      @contact_dates ||= begin
        contacts = @cls_dates.select { |date| stay_window.cover?(date) }
        [engagement_date_in_stay, path_status_date_in_stay].compact.each do |date|
          contacts << date unless contacts.include?(date)
        end
        service_dates = path_services.map(&:date_provided).select { |date| stay_window.cover?(date) }
        contacts + service_dates.uniq.reject { |date| contacts.include?(date) }
      end
    end

    # { '2025-12-01' => [TypeProvided, ...] }, one entry per service in the report range, duplicates included
    def services_by_date
      by_iso_date(path_services, &:type_provided)
    end

    # { '2025-12-01' => [[TypeProvided, ReferralOutcome], ...] }, one entry per referral in the report
    # range, duplicates included
    def referrals_by_date
      by_iso_date(path_referrals) { |referral| [referral.type_provided, referral.referral_outcome] }
    end

    def cmh_service_provided?
      cmh_service = HudHelper.util.path_services('Community mental health', true, raise_on_missing: true)
      path_services.any? { |service| service.type_provided == cmh_service }
    end

    def cmh_referral_provided_and_attained?
      cmh_referral = HudHelper.util.path_referral('Community mental health', true, raise_on_missing: true)
      attained = HudHelper.util.path_referral_outcome('Attained', true, raise_on_missing: true)
      path_referrals.any? do |referral|
        referral.type_provided == cmh_referral && referral.referral_outcome == attained
      end
    end

    # The report range clipped to the stay: [report start, entry].max .. [report end, exit].min
    private def stay_window
      @stay_window ||= begin
        window_start = [@report_range.begin, @enrollment.EntryDate].max
        window_end = [@report_range.end, @enrollment.exit&.ExitDate].compact.min
        window_start..window_end
      end
    end

    private def engagement_date_in_stay
      date = @enrollment.DateOfEngagement
      date if stay_window.cover?(date)
    end

    private def path_status_date_in_stay
      enrolled_yes = HudHelper.util.no_yes('Yes', true, raise_on_missing: true)
      return unless @enrollment.ClientEnrolledInPATH == enrolled_yes

      date = @enrollment.DateOfPATHStatus
      date if stay_window.cover?(date)
    end

    # Same record type the Service.path_service scope selects
    private def path_services
      @path_services ||= begin
        path_service_type = HudHelper.util.record_type('PATH Service', true)
        @service_rows.select { |row| row.record_type == path_service_type }
      end
    end

    # Same record type the Service.path_referral scope selects
    private def path_referrals
      @path_referrals ||= begin
        path_referral_type = HudHelper.util.record_type('PATH Referral', true)
        @service_rows.select { |row| row.record_type == path_referral_type }
      end
    end

    private def by_iso_date(rows, &value)
      rows_by_date = rows.group_by(&:date_provided)
      # Explicit ISO keys: the jsonb encoder would otherwise use Date#to_s ("Jan 29, 2025")
      rows_by_date.to_h do |date, rows_on_date|
        [date.iso8601, rows_on_date.map(&value)]
      end
    end
  end
end
