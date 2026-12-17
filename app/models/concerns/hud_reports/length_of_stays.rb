###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Required concerns:
#   HudReports:Households for HoH
#
# Required accessors:
#   a_t: Arel Type for the universe model
#   enrollment_scope: ServiceHistoryEnrollment scope for the enrollments included in the report
#   report_end_date: end date for report
#
# Required universe fields:
#   last_date_in_program: Date
#   length_of_stay: Integer
#   destination: Integer (HUD destination codes)
#   project_type: Integer (HUD project type codes)
#
module HudReports::LengthOfStays
  extend ActiveSupport::Concern

  included do
    private def stayers_clause
      a_t[:last_date_in_program].eq(nil).or(a_t[:last_date_in_program].gt(report_end_date))
    end

    private def leavers_clause
      a_t[:last_date_in_program].lteq(report_end_date)
    end

    # Heads of households and adult stayers in the project 365 days or more
    private def hoh_lts_stayer_ids
      @hoh_lts_stayer_ids ||= lts_stayer_ids(clause: hoh_clause, id_field: :head_of_household_id)
    end

    # Adult stayers with 365+ days regardless of HoH stay length.
    # Per HUD clarification: include adult stayers with 365+ days even when HoH has < 365 days.
    private def adult_lts_stayer_ids
      @adult_lts_stayer_ids ||= lts_stayer_ids(clause: adult_clause, id_field: a_t[:id])
    end

    # Per HMIS Glossary, ES-NBN (project_type 1) uses bed_nights, all others use length_of_stay
    # should include any adult stayer present when the head of household’s stay is 365 days or more,
    # even if that adult has not been in the household that long.
    private def lts_stayer_ids(clause:, id_field:)
      # ES-NBN projects (project_type 1) use bed_nights
      nbn_ids = universe.members.where(
        clause.
          and(stayers_clause).
          and(a_t[:project_type].eq(1)).
          and(a_t[:bed_nights].gteq(365)),
      ).pluck(id_field)

      # All other project types use length_of_stay
      other_ids = universe.members.where(
        clause.
          and(stayers_clause).
          and(a_t[:project_type].not_eq(1)).
          and(a_t[:length_of_stay].gteq(365)),
      ).pluck(id_field)

      (nbn_ids + other_ids).uniq
    end

    # Heads of households and adult stayers in the project 365 days or more, including any adult
    # stayer whose head of household's stay is not longer than 365 days
    private def hoh_and_adult_lts_stayer_clause
      # Every adult and hoh members of a households whose head of household is a long-term stayer
      members_of_lts_stayer_households = a_t[:head_of_household_id].in(hoh_lts_stayer_ids).
        and(adult_or_hoh_clause)
      # Plus adult stayers whose own stay is 365 days or more, even when their head of household's is not
      members_of_lts_stayer_households.or(a_t[:id].in(adult_lts_stayer_ids))
    end

    private def hoh_entry_dates
      @hoh_entry_dates ||= {}.tap do |entries|
        enrollment_scope.where(client_id: client_scope).heads_of_households.
          find_each do |enrollment|
          entries[enrollment[:head_of_household_id]] ||= enrollment.first_date_in_program
        end
      end
    end

    private def hoh_move_in_dates
      @hoh_move_in_dates ||= {}.tap do |entries|
        enrollment_scope.where(client_id: client_scope).heads_of_households.
          find_each do |enrollment|
          entries[enrollment[:head_of_household_id]] ||= enrollment.move_in_date
        end
      end
    end

    # Given the reporting period, how long has the client been in the enrollment
    # Method 1 – Using Start/Exit Dates
    # Use when ( [project type] = 1 and [emergency shelter tracking method] = 0 ) Or ( [project type] = 2 or 8 ). Bed nights = [minimum of ( [project exit date], [report end date] + 1) ]
    # – [maximum of ( [project start date], [report start date] ) ]
    # Remove [report start date] from above formula if the count of bed nights extends prior to the report date range, i.e.
    # determining Length of Stay from the beginning of the client’s stay in the project.
    private def stay_length(enrollment)
      end_date = [
        enrollment.last_date_in_program,
        report_end_date + 1.days,
      ].compact.min
      (end_date - enrollment.first_date_in_program).to_i
    end

    private def bed_nights(enrollment)
      enrollment.bed_nights(end_date: report_end_date)
    end

    private def time_to_move_in(enrollment)
      move_in_date = appropriate_move_in_date(enrollment)
      return nil unless move_in_date.present?

      (move_in_date - enrollment.first_date_in_program).to_i
    end

    private def date_to_street(enrollment, reporting_age, hoh_enrollment)
      return hoh_enrollment&.enrollment&.DateToStreetESSH if reporting_age.present? && reporting_age <= 17 && hoh_enrollment&.first_date_in_program == enrollment.first_date_in_program

      enrollment.enrollment.DateToStreetESSH
    end

    private def approximate_time_to_move_in(enrollment, reporting_age, hoh_enrollment)
      # PSH/RRH w/ move in date
      # OR project type 7 (other) with Funder 35 (Pay for Success)
      valid_ph_project_types = ::HudHelper.util.permanent_housing_project_types - [::HudHelper.util.project_type_brief('PH - OPH', true)]
      valid_ph_enrollment = enrollment.project_type.in?(valid_ph_project_types)
      other_pay_for_success = enrollment.project_type.in?([::HudHelper.util.project_type_brief('Other', true)]) && enrollment.project.pay_for_success?
      move_in_date = if valid_ph_enrollment || other_pay_for_success
        appropriate_move_in_date(enrollment) || enrollment.first_date_in_program
      else
        enrollment.first_date_in_program
      end
      # DateToStreetESSH needs to be pulled from HoH if not available on client
      # This applies to any household member whose age is <= 17 (calculated according to the HMIS Reporting Glossary), regardless of their relationship to the head of household, but not clients of unknown age.
      dts = date_to_street(enrollment, reporting_age, hoh_enrollment)
      return nil if dts.blank? || move_in_date.nil? || dts > move_in_date

      (move_in_date - dts).to_i
    end

    # Household members already in the household when the head of household moves into housing have the same [housing move-in date] as the head of household. For household members joining the household after it is already in housing, use the person’s [project start date] as their [housing move-in date].
    private def appropriate_move_in_date(enrollment)
      # Use the move-in-date if provided
      move_in_date = enrollment.move_in_date
      return move_in_date if move_in_date.present?

      hoh_move_in_date = hoh_move_in_date_for(enrollment)
      return nil unless hoh_move_in_date.present?
      return hoh_move_in_date if enrollment.first_date_in_program < hoh_move_in_date

      enrollment.first_date_in_program
    end

    private def hoh_move_in_date_for(enrollment)
      hoh_move_in_dates[enrollment[:head_of_household_id]]
    end

    # Generate length of stay clauses
    # - When field is provided: returns simple clauses using that field
    # - When field is nil: returns combined clauses that use bed_nights for ES-NBN (project_type 1)
    #   and length_of_stay for all other project types (per HMIS Glossary "Length of Stay in Project")
    private def lengths(field: nil)
      if field.present?
        # Simple case: use the provided field directly
        generate_length_clauses(field)
      else
        # Combined case: project-type aware (ES-NBN uses bed_nights, others use length_of_stay)
        bed_night_clauses = generate_length_clauses(a_t[:bed_nights])
        length_of_stay_clauses = generate_length_clauses(a_t[:length_of_stay])

        {}.tap do |combined|
          bed_night_clauses.keys.each do |key|
            nbn_clause = a_t[:project_type].eq(1).and(bed_night_clauses[key])
            other_clause = a_t[:project_type].not_eq(1).and(length_of_stay_clauses[key])
            combined[key] = nbn_clause.or(other_clause)
          end
        end.freeze
      end
    end

    # Generate the actual Arel clauses for length ranges
    private def generate_length_clauses(field)
      {
        '7 days or less' => field.between(0..7),
        '0 to 7 days' => field.between(0..7),
        '8 to 14 days' => field.between(8..14),
        '15 to 21 days' => field.between(15..21),
        '22 to 30 days' => field.between(22..30),
        '30 days or less' => field.lteq(30),
        '31 to 60 days' => field.between(31..60),
        '61 to 90 days' => field.between(61..90),
        '61 to 180 days' => field.between(61..180),
        '91 to 180 days' => field.between(91..180),
        '181 to 365 days' => field.between(181..365),
        '366 to 730 days (1-2 Yrs)' => field.between(366..730),
        '731 to 1,095 days (2-3 Yrs)' => field.between(731..1_095),
        '731 days or more' => field.gteq(731),
        '1,096 to 1,460 days (3-4 Yrs)' => field.between(1_096..1_460),
        '1,461 to 1,825 days (4-5 Yrs)' => field.between(1_461..1_825),
        'More than 1,825 days (> 5 Yrs)' => field.gteq(1_825),
        'Data Not Collected' => field.eq(nil),
        'Total' => Arel.sql('1=1'),
      }.freeze
    end
  end
end
