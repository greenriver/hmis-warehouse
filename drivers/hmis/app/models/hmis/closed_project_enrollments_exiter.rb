###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Exits every open household in a closed project on the project's operating end date, with
# destination "No exit interview completed". Each household is exited in its own transaction
# by Hmis::EnrollmentExitCreator.
#
# Households that can't be exited cleanly are left open and returned with a reason:
# - the enrollment has no HouseholdID (possible in imported data). Each one is reported on its own, by enrollment id
# - any member has an incomplete (WIP) enrollment
# - any open member entered after the end date
# - any open member entered on the end date, in a project that doesn't allow same-day exits
# - any open member's enrollment is the source or target of an active CE referral
# - the exit failed validation (the error is reported to Sentry and the remaining households are still processed)
#
# Only one run per project at a time: a run holds a per-project advisory lock, and a concurrent run
# raises AlreadyRunningError instead of creating duplicate Exit records.
class Hmis::ClosedProjectEnrollmentsExiter
  class AlreadyRunningError < StandardError; end

  SKIP_REASONS = {
    missing_household_id: 'The enrollment has no Household ID',
    incomplete_enrollment: 'A household member has an incomplete enrollment',
    entry_after_end_date: 'A household member entered after the project end date',
    same_day_exit: 'A household member entered on the project end date, and this project does not allow same-day exits',
    active_ce_referral: 'A household member has an active Coordinated Entry referral',
    exit_failed: 'The exit could not be saved',
  }.freeze

  Result = Struct.new(:exited_household_ids, :exited_enrollment_count, :skipped_households, keyword_init: true)
  # household_id is nil, and enrollment_id is set, only for an enrollment with no HouseholdID
  SkippedHousehold = Struct.new(:household_id, :enrollment_id, :reason, keyword_init: true)

  def self.call(**args)
    new(**args).call
  end

  def self.project_closed?(project)
    project.operating_end_date.present? && project.operating_end_date <= Date.current
  end

  def initialize(project:, acting_user:)
    @project = project
    @acting_user = acting_user
  end

  def call
    raise ArgumentError, 'Project must have an operating end date on or before today' unless self.class.project_closed?(@project)

    result = nil
    # Session-level lock, so each household's exit still commits in its own transaction.
    ::GrdaWarehouseBase.with_advisory_lock(lock_name, timeout_seconds: 0) do
      result = exit_households
    end
    raise AlreadyRunningError, 'Enrollments in this project are already being exited' unless result

    result
  end

  private

  def lock_name
    "#{self.class.name.demodulize}_project_#{@project.id}"
  end

  def exit_households
    open_enrollments, missing_household = @project.enrollments.open_excluding_wip.to_a.partition { |e| e.household_id.present? }
    enrollments_by_household = open_enrollments.group_by(&:household_id)
    wip_household_ids = @project.enrollments.in_progress.where(HouseholdID: enrollments_by_household.keys).distinct.pluck(:HouseholdID).to_set
    ce_household_ids = household_ids_with_active_ce_referral(open_enrollments)

    exited_household_ids = []
    exited_enrollment_count = 0
    # Without a HouseholdID we can't find the rest of the household, so leave these open for a person to fix
    skipped_households = missing_household.sort_by(&:id).map do |enrollment|
      SkippedHousehold.new(household_id: nil, enrollment_id: enrollment.id, reason: SKIP_REASONS.fetch(:missing_household_id))
    end

    enrollments_by_household.sort_by(&:first).each do |household_id, enrollments|
      reason = skip_reason(enrollments, wip: wip_household_ids.include?(household_id), ce_referral: ce_household_ids.include?(household_id))
      if reason
        skipped_households << SkippedHousehold.new(household_id: household_id, reason: SKIP_REASONS.fetch(reason))
        next
      end

      begin
        Hmis::EnrollmentExitCreator.call(
          enrollment_id: enrollments.first.id,
          exit_date: end_date,
          exit_household_members: true,
          acting_user_id: @acting_user.id,
        )
      rescue ActiveRecord::RecordInvalid => e
        # The household's transaction rolled back. Report it and keep exiting the other households.
        Sentry.capture_exception(e)
        skipped_households << SkippedHousehold.new(household_id: household_id, reason: SKIP_REASONS.fetch(:exit_failed))
        next
      end
      exited_household_ids << household_id
      exited_enrollment_count += enrollments.size
    end

    Result.new(exited_household_ids: exited_household_ids, exited_enrollment_count: exited_enrollment_count, skipped_households: skipped_households)
  end

  def end_date
    @project.operating_end_date
  end

  def skip_reason(enrollments, wip:, ce_referral:)
    return :incomplete_enrollment if wip
    return :entry_after_end_date if enrollments.any? { |e| e.entry_date > end_date }
    return :same_day_exit if !@project.allows_same_day_exit? && enrollments.any? { |e| e.entry_date == end_date }
    return :active_ce_referral if ce_referral

    nil
  end

  def household_ids_with_active_ce_referral(enrollments)
    return Set.new unless Hmis::Ce.configuration.enabled?
    return Set.new if enrollments.empty?

    rf_t = Hmis::Ce::Referral.arel_table
    enrollment_ids = enrollments.map(&:id)
    referenced_ids = Hmis::Ce::Referral.active.
      where(rf_t[:source_enrollment_id].in(enrollment_ids).or(rf_t[:target_enrollment_id].in(enrollment_ids))).
      pluck(:source_enrollment_id, :target_enrollment_id).
      flatten.
      compact.
      to_set

    enrollments.select { |e| referenced_ids.include?(e.id) }.map(&:household_id).to_set
  end
end
