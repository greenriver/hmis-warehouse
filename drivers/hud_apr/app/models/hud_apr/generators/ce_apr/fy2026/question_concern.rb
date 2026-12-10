###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HudApr::Generators::CeApr::Fy2026::QuestionConcern
  extend ActiveSupport::Concern

  # Covers the CoC lookup, latest_ce_assessment and latest_ce_event, which read each project's CoCs and CE participation
  CE_ENROLLMENT_PRELOADS = {
    enrollment: [
      :disabilities_at_entry,
      { project: :project_cocs },
      { assessments: { enrollment: { project: :ce_participations } } },
    ],
    project: :ce_participations,
    client: [
      :source_assessments,
      { source_events: { enrollment: { project: :ce_participations } } },
    ],
  }.freeze

  included do
    # By default, only include members with assessments
    def self.filter_universe_members(associations)
      associations.reject { |_, row| row[:ce_assessment_date].blank? }
    end

    def needs_ce_assessments?
      true
    end

    private def clients_with_enrollments(batch, scope: enrollment_scope, preloads: CE_ENROLLMENT_PRELOADS)
      with_service_history_snapshot do
        client_ids = batch.map(&:id)
        assessed_enrollments = scope.
          joins(:project, enrollment: :assessments).
          preload(**preloads).
          merge(GrdaWarehouse::Hud::Project.coc_funded).
          where(client_id: client_ids).
          order(as_t[:AssessmentDate].asc).
          to_a
        # Filter before building household_keys, so a client dropped by the service check doesn't pull
        # their household members into the second list
        assessed_clients = with_active_service(assessed_enrollments).group_by(&:client_id)

        other_client_ids = client_ids - assessed_clients.keys
        household_keys = assessed_clients.values.map(&:last).map { |enrollment| [enrollment.data_source_id, enrollment.household_id] }

        other_household_members = ce_household_member_enrollments(
          scope,
          preloads,
          other_client_ids,
          household_keys,
        )

        non_household_client_ids = other_client_ids - other_household_members.keys

        non_household_enrollments = scope.
          joins(:project).
          preload(**preloads).
          merge(GrdaWarehouse::Hud::Project.coc_funded).
          where(client_id: non_household_client_ids).
          order(first_date_in_program: :asc).
          to_a
        non_household_members = with_active_service(non_household_enrollments).group_by(&:client_id)

        assessed_clients.
          merge(other_household_members).
          merge(non_household_members)
      end
    end

    # Enrollments for clients in the batch who share a household with an assessed client, grouped by client_id
    private def ce_household_member_enrollments(scope, preloads, client_ids, household_keys)
      # An empty tuple list renders as `AND ()`, which is invalid SQL
      return {} if household_keys.empty?

      household_enrollments = scope.
        joins(:project).
        preload(**preloads).
        merge(GrdaWarehouse::Hud::Project.coc_funded).
        where.not(household_id: nil).
        where(client_id: client_ids).
        where([:data_source_id, :household_id] => household_keys).
        order(first_date_in_program: :asc).
        to_a
      with_active_service(household_enrollments).group_by(&:client_id)
    end

    # private def enrollment_scope_without_preloads
    #   scope = GrdaWarehouse::ServiceHistoryEnrollment.
    #     entry.
    #     open_between(start_date: @report.start_date, end_date: @report.end_date).
    #     joins(enrollment: :assessments).
    #     merge(GrdaWarehouse::Hud::Assessment.within_range(@report.start_date..@report.end_date))
    #   scope = scope.in_project(@report.project_ids) if @report.project_ids.present? # for consistency with client_scope
    #   scope
    # end

    # Only include ages for clients who were present on the assessment date
    private def ages_for(household_id, date)
      return [] unless households[household_id]

      households[household_id].reject do |client|
        client[:entry_date] > date || client[:exit_date].present? && client[:exit_date] < date
      end.map do |client|
        GrdaWarehouse::Hud::Client.age(date: date, dob: client[:dob])
      end
    end

    # Only include clients who were present on the assessment date
    private def household_member_data(enrollment, date)
      # return nil unless enrollment[:head_of_household]

      active_members = households[get_hh_id(enrollment)] || []
      active_members.reject do |client|
        client[:entry_date] > date || client[:exit_date].present? && client[:exit_date] < date
      end
    end
  end
end
