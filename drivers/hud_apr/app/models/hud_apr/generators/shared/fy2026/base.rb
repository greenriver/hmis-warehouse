###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HudApr::Generators::Shared::Fy2026
  class Base < ::HudReports::QuestionBase
    include ArelHelper
    include SafeInspectable
    include HudReports::Util
    include HudReports::Clients
    include HudReports::Ages
    include HudReports::Households
    include HudReports::Destinations
    include HudReports::Veterans
    include HudReports::LengthOfStays
    include HudReports::Incomes

    def to_s
    end

    def label_for(key)
      field_labels.fetch(key)
    end

    def field_labels
      {
        dkptr: 'Client Doesn’t Know/Prefers Not to Answer',
        info_missing: 'Information Missing',
        data_not_collected: 'Data Not Collected',
      }
    end

    def question_sheet(question:)
      sheet = HudReports::QuestionSheet.new(report: @report, question: question)
      if block_given?
        builder = sheet.builder
        yield(builder)
        sheet.build(builder)
      end
      sheet
    end

    def self.filter_universe_members(associations)
      associations
    end
    # DEV NOTES: These can be run like so:
    # options = {user_id: 1, coc_code: 'KY-500', start_date: '2018-10-01', end_date: '2019-09-30', project_ids: [1797], generator_class: 'HudApr::Generators::Apr::Fy2023::Generator'}
    # HudApr::Generators::Shared::Fy2026::QuestionFour.new(options: options).run!

    # report = HudReports::ReportInstance.find(9)
    # generator = HudApr::Generators::Caper::Fy2023::Generator.new(report)
    # r = HudApr::Generators::Caper::Fy2023::QuestionFive.new(generator, report)

    private def universe
      add_apr_clients unless apr_clients_populated?

      @universe ||= @report.universe(self.class.question_number)
    end

    def needs_ce_assessments?
      false
    end

    private def add_apr_clients # rubocop:disable Metrics/PerceivedComplexity, Metrics/CyclomaticComplexity, Metrics/AbcSize
      @generator.client_scope.find_in_batches(batch_size: batch_size) do |batch|
        enrollments_by_client_id, pit_bed_nights, bed_night_totals = with_service_history_snapshot do
          loaded = clients_with_enrollments(batch)
          loaded_enrollments = loaded.values.flatten
          [loaded, pit_bed_nights_for(loaded_enrollments), bed_night_totals_for(loaded_enrollments)]
        end
        # Pre-calculate some values
        household_types = {}
        household_assessment_required = {}
        approximate_move_in_dates = {}
        dates_to_street = {}
        enrollments_by_client_id.each do |_, enrollments|
          last_service_history_enrollment = enrollments.last
          enrollment = last_service_history_enrollment.enrollment
          source_client = enrollment.client
          next unless source_client.present?

          client_start_date = [@report.start_date, last_service_history_enrollment.first_date_in_program].max
          age = source_client.age_on(client_start_date)

          hh_id = get_hh_id(last_service_history_enrollment)
          hoh_enrollment = hoh_enrollments[hh_id]
          # The annual assessment anniversary follows the household's earliest head of household, who may
          # have exited before the report period and so may not be in hoh_enrollments
          annual_hoh_enrollment = household_hoh_enrollments[hh_id] || hoh_enrollment
          household_assessment_required[last_service_history_enrollment.client_id] = annual_assessment_expected?(hoh_enrollment: annual_hoh_enrollment, enrollment: last_service_history_enrollment, report_end_date: @report.end_date)
          end_date = if needs_ce_assessments?
            # Only HoHs get CE assessments, so we prefer their entry date
            hoh_enrollment&.first_date_in_program || last_service_history_enrollment.first_date_in_program
          else
            last_service_history_enrollment.first_date_in_program
          end
          date = [
            @report.start_date,
            end_date,
          ].max
          household_types[hh_id] = household_makeup(hh_id, date)
          approximate_move_in_dates[last_service_history_enrollment.client_id] = approximate_time_to_move_in(last_service_history_enrollment, age, hoh_enrollment)
          dates_to_street[last_service_history_enrollment.client_id] = date_to_street(last_service_history_enrollment, age, hoh_enrollment)
        end

        pending_associations = {}
        processed_source_clients = Set.new
        # Re-shape client to APR Client shape
        batch.each do |client|
          # Fetch enrollments for destination client
          enrollments = enrollments_by_client_id[client.id]
          next unless enrollments.present?

          last_service_history_enrollment = enrollments.last
          hh_id = get_hh_id(last_service_history_enrollment)
          # Fetch the Head of Household's enrollment, but if we don't have a head, just use ours
          hoh_enrollment = hoh_enrollments[hh_id] || last_service_history_enrollment
          # Annual assessment timing is anchored on the household's HoH even when they exited before
          # the report period, so it does not use the HoH enrollment above
          annual_hoh_enrollment = household_hoh_enrollments[hh_id] || hoh_enrollment
          if needs_ce_assessments?
            ce_latest_assessment = latest_ce_assessment(last_service_history_enrollment, hoh_enrollment)
            ce_latest_event = latest_ce_event(last_service_history_enrollment, hoh_enrollment, ce_latest_assessment)
            #
            # Adjust last service history enrollment if falls outside assessment date
            if ce_latest_assessment.present?
              last_service_history_enrollment = enrollments.
                select do |e|
                  ce_latest_assessment.AssessmentDate.between?(
                    e.first_date_in_program,
                    e.last_date_in_program || @report.end_date,
                  )
                end.last
            end
          end
          next if last_service_history_enrollment.nil?

          enrollment = last_service_history_enrollment.enrollment
          source_client = enrollment.client
          next unless source_client

          # ensure enrollment is in the correct CoC (step 6 of report universe for the CE APR)
          # If the enrolment is in a project that only operates in one CoC, use the project's CoC
          # Use the HoH's CoC (as CoC is only collected for the HoH)
          enrollment.enrollment_coc = if enrollment.project.project_cocs.one?
            enrollment.project.project_cocs.first.coc_code
          else
            hoh_enrollment&.enrollment&.enrollment_coc
          end

          # Ignore any enrollment where the CoC is not in the chosen set
          # Step 7. of the CE APR, but really all APR related should work this way.  Filter the assessments/events, keeping only those where the CoC code assigned in step 6 matches the CoC on which the report is being run.
          next unless enrollment.enrollment_coc.in?(@report.coc_codes)

          client_start_date = [@report.start_date, last_service_history_enrollment.first_date_in_program].max

          exit_date = last_service_history_enrollment.last_date_in_program
          exit_record = last_service_history_enrollment.enrollment if exit_date.present? && exit_date <= @report.end_date

          income_at_start = enrollment.income_benefits_at_entry
          income_at_annual_assessment = annual_assessment(enrollment, annual_hoh_enrollment.first_date_in_program)
          income_at_exit = exit_record&.income_benefits_at_exit

          disabilities = enrollment.disabilities.select { |disability| [1, 2, 3].include?(disability.DisabilityResponse) }
          relevant_disability_records = enrollment.disabilities.select { |d| d.InformationDate <= @report.end_date }
          disabilities_at_entry = relevant_disability_records.select { |d| d.DataCollectionStage == 1 }
          disabilities_at_exit = relevant_disability_records.select { |d| d.DataCollectionStage == 3 }
          max_disability_date_in_report = relevant_disability_records.map(&:InformationDate).select { |date| date <= @report.end_date }.max
          disabilities_latest_in_report = relevant_disability_records.select { |d| d.InformationDate == max_disability_date_in_report }
          max_disability_date_overall = enrollment.disabilities.map(&:InformationDate).max
          disabilities_latest_overall = enrollment.disabilities.select { |d| d.InformationDate == max_disability_date_overall }

          # Need to sort by information date, then DateUpdated to catch the most-recent
          # added for the Datalab test kit
          health_and_dv = enrollment.health_and_dvs.
            select do |h|
              h.InformationDate && h.InformationDate <= @report.end_date && !h.DomesticViolenceSurvivor.nil?
            end.
            max_by { |h| [h.InformationDate, h.DateUpdated] }

          last_bed_night = enrollment.services.select do |service|
            service.RecordType == 200 && service.DateProvided && service.DateProvided < @report.end_date
          end&.max_by(&:DateProvided)

          move_on_assistance = enrollment.services.select do |service|
            service.RecordType == 300 && service.DateProvided && service.DateProvided < @report.end_date
          end&.max_by(&:DateProvided)

          youth_education_status_at_entry = enrollment.youth_education_statuses.filter do |status|
            status.DataCollectionStage == 1 && status.InformationDate && status.InformationDate < @report.end_date
          end&.max_by(&:InformationDate)

          youth_education_status_at_exit = enrollment.youth_education_statuses.filter do |status|
            status.DataCollectionStage == 3 && status.InformationDate && status.InformationDate < @report.end_date
          end&.max_by(&:InformationDate)

          if processed_source_clients.include?(source_client.id)
            @notifier.ping "Duplicate source client: #{source_client.id} for destination client: #{client.id} in enrollment: #{enrollment.id}" if @send_notifications
            next
          end

          age = source_client.age_on(client_start_date)
          household_type = household_types[hh_id]
          # household_type = if age.blank? || age.negative?
          #   :unknown
          # else
          #   household_types[hh_id]
          # end
          hoh_anniversary_date = anniversary_date(entry_date: annual_hoh_enrollment.first_date_in_program, report_end_date: @report.end_date)
          # Households with required assessments are calculated earlier for performance reasons.
          # An APR is being submitted to verify assessment requirements for non-HoH adults entering the HH at a different date than the HoH.
          # e.g. If an adult enters 1 day prior HoH assessment date, is their assessment required on the HoH date (1 day later) or on the following year (1 year + 1 day later)
          #      If an adult enters 1 day after the HoH assessment date is their assessment due on the HoH date (1 year - 1 day later) or on the following year (2 years - 1 day)
          annual_assessment_expected = if age.present? && age >= 18
            household_assessment_required[last_service_history_enrollment.client_id] && last_service_history_enrollment.first_date_in_program < hoh_anniversary_date
          else
            household_assessment_required[last_service_history_enrollment.client_id]
          end

          household_calculation_date = if needs_ce_assessments?
            ce_latest_assessment&.AssessmentDate || hoh_enrollment&.first_date_in_program
          else
            last_service_history_enrollment.first_date_in_program
          end

          chronic_source = household_chronic_status(hh_id, last_service_history_enrollment.client_id)
          calculated_move_in_date = calculate_hh_move_in_date(hh_id, last_service_history_enrollment)
          # For non-PH projects, populate adjusted_move_in_date with entry date
          # For PH projects, keep nil if they haven't moved in
          is_ph_or_pfs_project = last_service_history_enrollment.ph? ||
            (last_service_history_enrollment.other? && last_service_history_enrollment.project.pay_for_success?)
          adjusted_move_in_date = calculated_move_in_date || (is_ph_or_pfs_project ? nil : last_service_history_enrollment.first_date_in_program)
          # Counted from calculated_move_in_date so the days agree with the date Q22c/Q27k filter their rows on.
          calculated_time_to_move_in = (calculated_move_in_date - last_service_history_enrollment.first_date_in_program).to_i if calculated_move_in_date.present? && calculated_move_in_date >= last_service_history_enrollment.first_date_in_program
          hoh_move_in_date = calculate_move_in_date(hh_id, hoh_enrollment)
          processed_source_clients << source_client.id

          destination = last_service_history_enrollment.destination
          destination_subsidy_type = exit_record&.exit&.DestinationSubsidyType
          # Filter out invalid destinations
          # requires valid rental subsidy type, this is a fix for bad data that the TUP checks
          destination = 99 if destination == 435 && ! destination_subsidy_type.in?(HudHelper.util('2026').rental_subsidy_types.keys)
          destination = 99 unless HudHelper.util('2026').valid_destinations.key?(destination)

          ce_hash = {}
          options = {
            client_id: source_client.id,
            destination_client_id: last_service_history_enrollment.client_id,
            data_source_id: source_client.data_source_id,
            personal_id: source_client.PersonalID,
            project_id: last_service_history_enrollment.project.id,
            report_instance_id: @report.id,
            source_enrollment_id: enrollment.id,

            age: age,
            alcohol_abuse_entry: [1, 3].include?(disabilities_at_entry.detect(&:substance?)&.DisabilityResponse),
            alcohol_abuse_exit: [1, 3].include?(disabilities_at_exit.detect(&:substance?)&.DisabilityResponse),
            alcohol_abuse_latest: [1, 3].include?(disabilities_latest_in_report.detect(&:substance?)&.DisabilityResponse),
            annual_assessment_expected: annual_assessment_expected,
            # anniversary dates are always based on HoH enrollment
            annual_assessment_in_window: annual_assessment_in_window?(annual_hoh_enrollment, income_at_annual_assessment&.InformationDate),
            approximate_time_to_move_in: approximate_move_in_dates[last_service_history_enrollment.client_id],
            came_from_street_last_night: enrollment.PreviousStreetESSH,
            chronic_disability_entry: disabilities_at_entry.detect(&:chronic?)&.DisabilityResponse,
            chronic_disability_exit: disabilities_at_exit.detect(&:chronic?)&.DisabilityResponse,
            chronic_disability_latest: disabilities_latest_in_report.detect(&:chronic?)&.DisabilityResponse,
            chronic_disability: disabilities.detect(&:chronic?).present?,
            chronically_homeless: chronic_source.try(:[], :chronic_status) || false,
            chronically_homeless_detail: chronic_source.try(:[], :chronic_detail) || {},
            currently_fleeing: health_and_dv&.CurrentlyFleeing,
            date_homeless: enrollment.DateToStreetESSH,
            date_of_engagement: last_service_history_enrollment.enrollment.DateOfEngagement,
            date_of_last_bed_night: last_bed_night&.DateProvided,
            move_on_assistance_provided: move_on_assistance&.TypeProvided,

            current_school_attend_at_entry: youth_education_status_at_entry&.CurrentSchoolAttend,
            most_recent_ed_status_at_entry: youth_education_status_at_entry&.MostRecentEdStatus,
            current_ed_status_at_entry: youth_education_status_at_entry&.CurrentEdStatus,

            current_school_attend_at_exit: youth_education_status_at_exit&.CurrentSchoolAttend,
            most_recent_ed_status_at_exit: youth_education_status_at_exit&.MostRecentEdStatus,
            current_ed_status_at_exit: youth_education_status_at_exit&.CurrentEdStatus,

            los_under_threshold: enrollment.LOSUnderThreshold,
            date_to_street: dates_to_street[last_service_history_enrollment.client_id],
            destination: destination,
            developmental_disability_entry: disabilities_at_entry.detect(&:developmental?)&.DisabilityResponse,
            developmental_disability_exit: disabilities_at_exit.detect(&:developmental?)&.DisabilityResponse,
            developmental_disability_latest: disabilities_latest_in_report.detect(&:developmental?)&.DisabilityResponse,
            developmental_disability: disabilities.detect(&:developmental?).present?,
            disabling_condition: enrollment.DisablingCondition,
            dob_quality: apr_client_dob_quality(source_client),
            dob: source_client.DOB,
            client_created_at: source_client.DateCreated || source_client.DateUpdated || DateTime.current,
            domestic_violence: health_and_dv&.DomesticViolenceSurvivor,
            domestic_violence_occurred: health_and_dv&.WhenOccurred,
            drug_abuse_entry: [2, 3].include?(disabilities_at_entry.detect(&:substance?)&.DisabilityResponse),
            drug_abuse_exit: [2, 3].include?(disabilities_at_exit.detect(&:substance?)&.DisabilityResponse),
            drug_abuse_latest: [2, 3].include?(disabilities_latest_in_report.detect(&:substance?)&.DisabilityResponse),
            enrollment_coc: enrollment.enrollment_coc,
            enrollment_created: enrollment.DateCreated || enrollment.DateUpdated || DateTime.current,
            exit_created: exit_record&.exit&.DateCreated,
            exit_destination_subsidy_type: destination_subsidy_type,
            first_date_in_program: last_service_history_enrollment.first_date_in_program,
            first_name: source_client.FirstName,
            sex: source_client.Sex || 99,
            head_of_household_id: last_service_history_enrollment.head_of_household_id,
            head_of_household: last_service_history_enrollment[:head_of_household],
            hiv_aids_entry: disabilities_at_entry.detect(&:hiv?)&.DisabilityResponse,
            hiv_aids_exit: disabilities_at_exit.detect(&:hiv?)&.DisabilityResponse,
            hiv_aids_latest: disabilities_latest_in_report.detect(&:hiv?)&.DisabilityResponse,
            hiv_aids: disabilities.detect(&:hiv?).present?,
            household_id: get_hh_id(last_service_history_enrollment),
            household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
            household_type: household_type,
            housing_assessment: last_service_history_enrollment.enrollment.exit&.HousingAssessment,
            income_date_at_annual_assessment: income_at_annual_assessment&.InformationDate,
            income_date_at_exit: income_at_exit&.InformationDate,
            income_date_at_start: income_at_start&.InformationDate,

            # Income from any source needs to be present in both a "cleaned" form and a "raw" form
            # The cleaned form ensures alignment between IncomeFromAnySource and the calculated TotalMonthlyIncome
            # as noted in the HMIS Glossary under the Determining Total and Earned Income section

            # raw
            income_from_any_source_at_annual_assessment_raw: income_at_annual_assessment&.IncomeFromAnySource,
            income_from_any_source_at_exit_raw: income_at_exit&.IncomeFromAnySource,
            income_from_any_source_at_start_raw: income_at_start&.IncomeFromAnySource,

            # cleaned
            income_from_any_source_at_annual_assessment: income_at_annual_assessment&.hud_income_from_any_source,
            income_from_any_source_at_exit: income_at_exit&.hud_income_from_any_source,
            income_from_any_source_at_start: income_at_start&.hud_income_from_any_source,
            income_sources_at_annual_assessment: income_sources(income_at_annual_assessment),
            income_sources_at_exit: income_sources(income_at_exit),
            income_sources_at_start: income_sources(income_at_start),
            income_total_at_annual_assessment: income_at_annual_assessment&.hud_total_monthly_income,
            income_total_at_exit: income_at_exit&.hud_total_monthly_income,
            income_total_at_start: income_at_start&.hud_total_monthly_income,
            # NOTE: this is used for data quality, and should only look at the most recent disability
            indefinite_and_impairs: disabilities_latest_overall.detect(&:indefinite_and_impairs?),
            insurance_from_any_source_at_annual_assessment: income_at_annual_assessment&.InsuranceFromAnySource,
            insurance_from_any_source_at_exit: income_at_exit&.InsuranceFromAnySource,
            insurance_from_any_source_at_start: income_at_start&.InsuranceFromAnySource,
            last_date_in_program: last_service_history_enrollment.last_date_in_program,
            last_name: source_client.LastName,
            bed_nights: last_service_history_enrollment.nbn? ? bed_night_totals.fetch(last_service_history_enrollment.id) : bed_nights(last_service_history_enrollment),
            length_of_stay: stay_length(last_service_history_enrollment),
            mental_health_problem_entry: disabilities_at_entry.detect(&:mental?)&.DisabilityResponse,
            mental_health_problem_exit: disabilities_at_exit.detect(&:mental?)&.DisabilityResponse,
            mental_health_problem_latest: disabilities_latest_in_report.detect(&:mental?)&.DisabilityResponse,
            mental_health_problem: disabilities.detect(&:mental?).present?,
            months_homeless: enrollment.MonthsHomelessPastThreeYears,
            move_in_date: last_service_history_enrollment.move_in_date,
            hoh_move_in_date: hoh_move_in_date,
            adjusted_move_in_date: adjusted_move_in_date,
            name_quality: source_client.NameDataQuality,
            non_cash_benefits_from_any_source_at_annual_assessment: income_at_annual_assessment&.BenefitsFromAnySource,
            non_cash_benefits_from_any_source_at_exit: income_at_exit&.BenefitsFromAnySource,
            non_cash_benefits_from_any_source_at_start: income_at_start&.BenefitsFromAnySource,
            # SHE other_clients_over_25 is computed at entry date, and we need to consider the report start date
            other_clients_over_25: ! only_youth?(
              OpenStruct.new(
                household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
                first_date_in_program: last_service_history_enrollment.first_date_in_program,
              ),
            ),
            overlapping_enrollments: overlapping_enrollments(enrollments, last_service_history_enrollment),
            # SHE parenting_youth is computed at entry date, and we need to consider the report start date
            parenting_youth: youth_parent?(
              OpenStruct.new(
                head_of_household: last_service_history_enrollment[:head_of_household],
                household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
                first_date_in_program: last_service_history_enrollment.first_date_in_program,
                age: age,
              ),
            ),
            pit_enrollments: pit_enrollment_info(enrollments, pit_bed_nights),
            physical_disability_entry: disabilities_at_entry.detect(&:physical?)&.DisabilityResponse,
            physical_disability_exit: disabilities_at_exit.detect(&:physical?)&.DisabilityResponse,
            physical_disability_latest: disabilities_latest_in_report.detect(&:physical?)&.DisabilityResponse,
            physical_disability: disabilities.detect(&:physical?).present?,
            prior_length_of_stay: enrollment.LengthOfStay,
            prior_living_situation: enrollment.LivingSituation,
            project_tracking_method: last_service_history_enrollment.project_tracking_method,
            project_type: last_service_history_enrollment.project_type,
            race_multi: source_client.race_multi.sort.join(','),
            # For data quality checks, we want all data instead of filtering out RaceNone responses when additional race data is included.
            # HMIS Reporting Glossary Reference: Data Quality - Q2: include records with an 8 or 9 indicated even if there is also a value of 1, 2, 3, 4, 5, 6, or 7 in the same field
            race_multi_include_race_none: source_client.race_multi_include_race_none.sort,
            relationship_to_hoh: enrollment.RelationshipToHoH,
            sexual_orientation: enrollment.sexual_orientation,
            ssn_quality: source_client.SSNDataQuality,
            ssn: source_client.SSN,
            subsidy_information: last_service_history_enrollment.enrollment.exit&.SubsidyInformation,
            substance_abuse_entry: disabilities_at_entry.detect(&:substance?)&.DisabilityResponse,
            substance_abuse_exit: disabilities_at_exit.detect(&:substance?)&.DisabilityResponse,
            substance_abuse_latest: disabilities_latest_in_report.detect(&:substance?)&.DisabilityResponse,
            substance_abuse: disabilities.detect(&:substance?).present?,
            time_to_move_in: calculated_time_to_move_in,
            times_homeless: enrollment.TimesHomelessPastThreeYears,
            translation_needed: enrollment.TranslationNeeded,
            preferred_language: enrollment.PreferredLanguage,
            preferred_language_different: enrollment.PreferredLanguageDifferent,
            veteran_status: source_client.VeteranStatus,
            pay_for_success: enrollment.project.pay_for_success?,
          }
          if needs_ce_assessments?
            ce_hash = {
              household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
              other_clients_over_25: ! only_youth?(
                OpenStruct.new(
                  household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
                  first_date_in_program: last_service_history_enrollment.first_date_in_program,
                ),
              ),
              parenting_youth: youth_parent?(
                OpenStruct.new(
                  head_of_household: last_service_history_enrollment[:head_of_household],
                  household_members: household_member_data(last_service_history_enrollment, household_calculation_date),
                  first_date_in_program: last_service_history_enrollment.first_date_in_program,
                  age: age,
                ),
              ),
              ce_assessment_date: ce_latest_assessment&.AssessmentDate,
              ce_assessment_type: ce_latest_assessment&.AssessmentType, # for Q9a
              ce_assessment_prioritization_status: ce_latest_assessment&.PrioritizationStatus, # for Q9b, Q9d
              ce_event_date: ce_latest_event&.EventDate,
              ce_event_event: ce_latest_event&.Event, # Q9c, Q9d
              ce_event_problem_sol_div_rr_result: ce_latest_event&.ProbSolDivRRResult,
              ce_event_referral_case_manage_after: ce_latest_event&.ReferralCaseManageAfter,
              ce_event_referral_result: ce_latest_event&.ReferralResult,
            }

          end

          pending_associations[client] = report_client_universe.new(options.merge(ce_hash))
        end

        # Import APR clients
        result = report_client_universe.import(
          pending_associations.values,
          on_duplicate_key_update: {
            conflict_target: [:client_id, :data_source_id, :report_instance_id],
            columns: pending_associations.values.first&.changes&.keys || [],
          },
        )
        apr_clients = report_client_universe.where(id: result.ids)

        # Attach APR Clients to relevant questions
        @report.build_for_questions.each do |question_number|
          universe_cell = @report.universe(question_number)
          generator = @generator.class.questions[question_number]
          universe_cell.add_universe_members(generator.filter_universe_members(pending_associations))
        end

        # Add any associated data that needs to be linked back to the apr clients
        client_living_situations = []
        apr_clients.each do |apr_client|
          last_enrollment = enrollments_by_client_id[apr_client.destination_client_id].last.enrollment
          situations = last_enrollment.current_living_situations
          engagement_date = last_enrollment.DateOfEngagement
          # If we're looking at SO or ES and don't have a CLS on the engagement date,
          # add one of type "37" - "Worker unable to determine" because it doesn't count as missing.
          if (last_enrollment.project.so? || last_enrollment.project.night_by_night?) && engagement_date.present? && ! situations.detect { |cls| cls.InformationDate == engagement_date }
            client_living_situations << apr_client.hud_report_apr_living_situations.build(
              information_date: engagement_date,
              living_situation: 37,
            )
          end
          situations.each do |living_situation|
            client_living_situations << apr_client.hud_report_apr_living_situations.build(
              information_date: living_situation.InformationDate,
              living_situation: living_situation.CurrentLivingSituation,
            )
          end
        end

        report_living_situation_universe.import(client_living_situations)

        if needs_ce_assessments?
          # Add any CE assessments and Events that occurred during the reporting period
          # regardless of enrollment
          assessments = []
          events = []
          apr_clients.each do |apr_client|
            last_enrollment = enrollments_by_client_id[apr_client.destination_client_id].last.enrollment
            last_enrollment.client.assessments.select do |assessment|
              assessment.AssessmentDate.present? &&
                assessment.AssessmentDate.between?(@report.start_date, @report.end_date) &&
                assessment.enrollment.project.id.in?(@report.project_ids) &&
                assessment.enrollment.project.participating_in_ce_on?(assessment.AssessmentDate)
            end.each do |assessment|
              assessments << apr_client.hud_report_ce_assessments.build(
                project_id: assessment.enrollment.project.id,
                assessment_date: assessment.AssessmentDate,
                assessment_level: assessment.AssessmentLevel,
              )
            end

            last_enrollment.client.events.select do |event|
              # NOTE: even though latest_ce_event may be 90 days after end of reporting period, Q10 is still fully limited by report range.
              event.EventDate.present? &&
                event.EventDate.between?(@report.start_date, @report.end_date) &&
                event.enrollment.project.id.in?(@report.project_ids) &&
                event.enrollment.project.participating_in_ce_on?(event.EventDate)
            end.each do |event|
              events << apr_client.hud_report_ce_events.build(
                project_id: event.enrollment.project.id,
                event_date: event.EventDate,
                event: event.Event,
                problem_sol_div_rr_result: event.ProbSolDivRRResult,
                referral_case_manage_after: event.ReferralCaseManageAfter,
                referral_result: event.ReferralResult,
              )
            end
          end

          report_ce_assessment_universe.import(assessments)
          report_ce_event_universe.import(events)
        end
      end
    end

    private def apr_client_dob_quality(source_client)
      # Full or partial
      return source_client.DOBDataQuality if source_client.DOB.present? && source_client.DOBDataQuality.in?([1, 2])
      # Doesn't know, prefers not to answer, or not collected
      return source_client.DOBDataQuality if source_client.DOB.blank? && source_client.DOBDataQuality.in?([8, 9, 99])

      # We're in a weird state
      99
    end

    private def apr_clients_populated?
      @report.report_cells.joins(universe_members: :apr_client).exists?
    end

    private def clients_with_enrollments(batch, scope: enrollment_scope, preloads: nil)
      scope = scope.preload(preloads) if preloads.present?
      with_service_history_snapshot do
        enrollments = scope.
          where(client_id: batch.map(&:id)).
          order(*by_entry_date).
          to_a
        with_active_service(enrollments).group_by(&:client_id)
      end
    end

    # The same rule as adjusted_move_in_date, so the days to move-in agree with who counts as housed.
    private def appropriate_move_in_date(enrollment)
      calculate_hh_move_in_date(get_hh_id(enrollment), enrollment)
    end

    # Callers, and the household head of household lookups, take the last row, so on a same-day tie
    # the descending id leaves the lowest enrollment id last. The service history row id changes on
    # rebuild, so it can't break the tie.
    private def by_entry_date
      [she_t[:first_date_in_program].asc, e_t[:id].desc]
    end

    # Runs a batch's service history reads in one REPEATABLE READ snapshot, so a rebuild that replaces
    # an entry row between loading it and reading its bed nights can't drop the enrollment. A rebuild
    # commits its new entry row before inserting that row's bed nights, so a snapshot taken between
    # those two steps still sees no bed nights; this narrows the race but can't close it.
    # Nested calls join the enclosing snapshot. Skips isolation when already in a transaction
    # (e.g. the test suite), as HouseholdContextBuilder#snapshot_universe! does.
    private def with_service_history_snapshot(&block)
      return yield if GrdaWarehouseBase.connection.open_transactions.positive?

      GrdaWarehouseBase.transaction(isolation: :repeatable_read, &block)
    end

    # Uses Method 2 Active Clients by Date of Service from the HMIS Glossary. Non-NBN project types
    # use Method 1 (always included); NBN enrollments need a bed night or an exit in the report range.
    # The bed nights are matched by the ids of the rows just loaded, so a service history rebuild
    # earlier in the run can't drop the enrollment.
    private def with_active_service(enrollments)
      nbn_enrollments = enrollments.select(&:nbn?)
      active_nbn_ids = nbn_ids_with_service(nbn_enrollments)
      enrollments.select { |enrollment| !enrollment.nbn? || active_nbn_ids.include?(enrollment.id) }
    end

    private def nbn_ids_with_service(nbn_enrollments)
      return Set.new if nbn_enrollments.empty?

      report_range = @report.start_date..@report.end_date
      # The loaded rows are entry rows, so an exit in range matches exit_within_date_range
      exited_ids = nbn_enrollments.
        select { |enrollment| enrollment.last_date_in_program.present? && report_range.cover?(enrollment.last_date_in_program) }.
        map(&:id)
      bed_night_ids = GrdaWarehouse::ServiceHistoryService.bed_night.
        service_excluding_extrapolated.
        service_within_date_range(start_date: @report.start_date, end_date: @report.end_date).
        where(service_history_enrollment_id: nbn_enrollments.map(&:id)).
        distinct.
        pluck(:service_history_enrollment_id)

      (exited_ids + bed_night_ids).to_set
    end

    # Per AAQ response, date of engagement `prior to` here should include the report end date
    # https://www.hudexchange.info/program-support/my-question/?askaquestionaction=public%3Amain.answer&key=EEE88B5C-17B7-4C2E-B6D667BF7F53A48D
    private def engaged?(enrollment)
      return true unless enrollment.so?
      return false if enrollment.enrollment.DateOfEngagement.blank?

      enrollment.enrollment.DateOfEngagement <= @report.end_date
    end

    # Per AAQ response, date of engagement `prior to` here should include the report end date
    # https://www.hudexchange.info/program-support/my-question/?askaquestionaction=public%3Amain.answer&key=EEE88B5C-17B7-4C2E-B6D667BF7F53A48D
    private def engaged_clause
      a_t[:project_type].not_eq(4).or(
        a_t[:project_type].eq(4).
        and(a_t[:date_of_engagement].lteq(@report.end_date).
        and(a_t[:date_of_engagement].not_eq(nil))),
      )
    end

    private def enrollment_scope
      preloads = {
        enrollment: [
          :disabilities,
          :current_living_situations,
          :services,
          :income_benefits,
          :income_benefits_at_exit,
          :income_benefits_at_entry,
          :income_benefits_annual_update,
          :health_and_dvs,
          :exit,
          :assessments,
          :youth_education_statuses,
          project: [
            :funders,
            :project_cocs,
          ],
          client: [
            assessments: [
              enrollment: :project,
            ],
            events: [
              enrollment: :project,
            ],
          ],
        ],
        client: [:source_events, :source_assessments],
        project: [],
      }
      enrollment_scope_without_preloads.preload(preloads)
    end

    private def enrollment_scope_without_preloads
      scope = GrdaWarehouse::ServiceHistoryEnrollment.
        entry.
        open_between(start_date: @report.start_date, end_date: @report.end_date).
        joins(:enrollment, :client, :project).
        merge(
          GrdaWarehouse::Hud::Enrollment.where(EnrollmentCoC: @report.coc_codes).
          or(GrdaWarehouse::Hud::Enrollment.where(EnrollmentCoC: nil)).
          or(GrdaWarehouse::Hud::Enrollment.where.not(EnrollmentCoC: HudHelper.util('2026').cocs.keys)),
        )
      scope = scope.in_project(@report.project_ids)
      scope
    end

    # Keyed by household_key, like hoh_enrollments. HouseholdHohEnrollments skips enrollments without a
    # HouseholdID, so the enrollment group fallback in household_key is never needed.
    private def household_hoh_enrollments
      @household_hoh_enrollments ||= HouseholdHohEnrollments.new(
        enrollment_scope: enrollment_scope_without_preloads,
        project_ids: @report.project_ids,
      ).to_h.transform_keys { |data_source_id, household_id| household_key(data_source_id, household_id, nil) }
    end

    private def pit_dates
      @pit_dates ||= [1, 4, 7, 10].map { |month| pit_date(month: month, before: @report.end_date) }
    end

    # Bed nights on each PIT date for a batch of loaded rows, keyed by PIT date:
    # - enrollment_ids: the batch's night-by-night rows with a bed night that night
    # - household_ids: keys (matching get_hh_id) of the batch's night-by-night HoH households in which
    #   anyone had a bed night that night. Other members may be in other batches, so this looks up
    #   fresh rows by household rather than by saved id.
    private def pit_bed_nights_for(enrollments)
      nbn_enrollments = enrollments.select(&:nbn?)
      bed_nights = pit_dates.index_with { { enrollment_ids: Set.new, household_ids: Set.new } }
      return bed_nights if nbn_enrollments.empty?

      enrollment_rows = GrdaWarehouse::ServiceHistoryService.bed_night.
        where(date: pit_dates, service_history_enrollment_id: nbn_enrollments.map(&:id)).
        distinct.
        pluck(:date, :service_history_enrollment_id)
      enrollment_rows.each do |date, enrollment_id|
        bed_nights[date][:enrollment_ids] << enrollment_id
      end

      household_pairs = nbn_enrollments.
        select { |enrollment| enrollment.head_of_household? && enrollment.household_id.present? }.
        map { |enrollment| [enrollment.data_source_id, enrollment.household_id] }.
        uniq
      return bed_nights if household_pairs.empty?

      household_rows = enrollment_scope_without_preloads.
        joins(:service_history_services).
        merge(GrdaWarehouse::ServiceHistoryService.bed_night.where(date: pit_dates)).
        where([:data_source_id, :household_id] => household_pairs).
        distinct.
        pluck(shs_t[:date], she_t[:data_source_id], she_t[:household_id])
      household_rows.each do |date, data_source_id, household_id|
        bed_nights[date][:household_ids] << household_key(data_source_id, household_id, nil)
      end

      bed_nights
    end

    # Total bed nights for each night-by-night row in a batch, keyed by row id, with 0 for a row that has
    # none. Must count the same nights as GrdaWarehouse::ServiceHistoryEnrollment#bed_nights.
    private def bed_night_totals_for(enrollments)
      nbn_enrollments = enrollments.select(&:nbn?)
      return {} if nbn_enrollments.empty?

      ids = nbn_enrollments.map(&:id)
      # The ids are repeated on the joined table because Postgres doesn't carry an IN list across a join.
      # The date range lets it skip yearly partitions.
      counts = GrdaWarehouse::ServiceHistoryService.bed_night.
        joins(:service_history_enrollment).
        where(service_history_enrollment_id: ids, date: nbn_enrollments.map(&:first_date_in_program).min..(@report.end_date + 1.day)).
        where(she_t[:id].in(ids)).
        where(shs_t[:date].gteq(she_t[:first_date_in_program])).
        where(she_t[:last_date_in_program].eq(nil).or(shs_t[:date].lt(she_t[:last_date_in_program]))).
        group(:service_history_enrollment_id).
        distinct.
        count(:date)

      ids.index_with(0).merge(counts)
    end

    # Returns :client, :household (Q8b only, see below), or nil
    private def pit_presence(enrollment, pit_date, pit_bed_nights)
      return nil unless enrollment.first_date_in_program <= pit_date

      if enrollment.nbn?
        bed_nights = pit_bed_nights[pit_date]
        # Night-by-night shelters must use bed night records indicating household presence on each
        # point in time night, so the exit date is not compared
        return :client if bed_nights[:enrollment_ids].include?(enrollment.id)
        # Q8b reports a household via its HoH, so include the HoH when only other members were present
        return :household if enrollment.head_of_household? && bed_nights[:household_ids].include?(get_hh_id(enrollment))

        return nil
      end

      present = if enrollment.project_type.in?([3, 13]) || enrollment.enrollment.project.pay_for_success?
        # PSH/RRH OR project type 7 (other) with Funder 35 (Pay for Success)
        move_in_date = calculate_hh_move_in_date(get_hh_id(enrollment), enrollment)
        (enrollment.last_date_in_program.nil? || enrollment.last_date_in_program > pit_date) && # Exclude exit date
          move_in_date.present? && # Check that move in date is present and is before the PIT data and on or after the entry date
          move_in_date <= pit_date &&
          move_in_date >= enrollment.first_date_in_program
      elsif enrollment.project_type.in?([0, 2, 8, 9, 10]) # Other residential
        enrollment.last_date_in_program.nil? || enrollment.last_date_in_program > pit_date # Exclude exit date
      else # Other project types (4, 6, 7, 11, 12, 14)
        enrollment.last_date_in_program.nil? || enrollment.last_date_in_program >= pit_date # Include the exit date
      end
      present ? :client : nil
    end

    private def pit_enrollment_info(enrollments, pit_bed_nights)
      pit_dates.map do |pit_date|
        enrollments_for_date = enrollments.filter_map do |enrollment|
          presence = pit_presence(enrollment, pit_date, pit_bed_nights)
          next unless presence

          {
            first_date_in_program: enrollment.first_date_in_program,
            last_date_in_program: enrollment.last_date_in_program,
            project_type: enrollment.project_type,
            project_tracking_method: enrollment.project_tracking_method,
            move_in_date: calculate_hh_move_in_date(get_hh_id(enrollment), enrollment),
            relationship_to_hoh: enrollment.enrollment.relationship_to_hoh,
            household_presence_only: presence == :household,
          }
        end
        # Explicit ISO key: the Q7b/Q8b queries look it up with pit_date.iso8601, and a bare Date
        # key would be encoded via Date#to_s ("Jan 29, 2025", see legacy_rails_conversions.rb)
        [pit_date.iso8601, enrollments_for_date]
      end.to_h.select { |_, v| v.present? }
    end

    delegate :client_scope, to: :@generator
    delegate :end_date, to: :@report, prefix: :report

    private def report_client_universe
      HudApr::Fy2020::AprClient
    end

    private def report_living_situation_universe
      HudApr::Fy2020::AprLivingSituation
    end

    private def report_ce_assessment_universe
      HudApr::Fy2020::CeAssessment
    end

    private def report_ce_event_universe
      HudApr::Fy2020::CeEvent
    end

    private def a_t
      @a_t ||= report_client_universe.arel_table
    end

    private def disability_clauses(suffix)
      {
        'Mental Health Disorder' => a_t["mental_health_problem_#{suffix}".to_sym].eq(1),
        'Alcohol Use Disorder' => a_t["alcohol_abuse_#{suffix}".to_sym].eq(true).
          and(a_t["drug_abuse_#{suffix}".to_sym].eq(false)),
        'Drug Use Disorder' => a_t["drug_abuse_#{suffix}".to_sym].eq(true).
          and(a_t["alcohol_abuse_#{suffix}".to_sym].eq(false)),
        'Both Alcohol and Drug Use Disorders' => a_t["alcohol_abuse_#{suffix}".to_sym].eq(true).
          and(a_t["drug_abuse_#{suffix}".to_sym].eq(true)),
        'Chronic Health Condition' => a_t["chronic_disability_#{suffix}".to_sym].eq(1),
        'HIV/AIDS' => a_t["hiv_aids_#{suffix}".to_sym].eq(1),
        'Developmental Disability' => a_t["developmental_disability_#{suffix}".to_sym].eq(1),
        'Physical Disability' => a_t["physical_disability_#{suffix}".to_sym].eq(1),
      }
    end

    private def income_types(suffix)
      {
        'Earned Income' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { Earned: 1 } } },
        'Unemployment Insurance' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { Unemployment: 1 } } },
        'Supplemental Security Income (SSI)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { SSI: 1 } } },
        'Social Security Disability Insurance (SSDI)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { SSDI: 1 } } },
        'VA Service - Connected Disability Compensation' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { VADisabilityService: 1 } } },
        'VA Non-Service Connected Disability Pension' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { VADisabilityNonService: 1 } } },
        'Private Disability Insurance' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { PrivateDisability: 1 } } },
        "Worker's Compensation" => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { WorkersComp: 1 } } },
        'Temporary Assistance for Needy Families (TANF)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { TANF: 1 } } },
        'General Assistance (GA)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { GA: 1 } } },
        'Retirement Income from Social Security' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { SocSecRetirement: 1 } } },
        'Pension or retirement income from a former job' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { Pension: 1 } } },
        'Child Support' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { ChildSupport: 1 } } },
        'Alimony and other spousal support' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { Alimony: 1 } } },
        'Other Source' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { OtherIncomeSource: 1 } } },
        'Adults with Income Information at Start and Annual Assessment/Exit' => a_t['income_from_any_source_at_start'].in([0, 1]).and(a_t["income_from_any_source_at_#{suffix}"].in([0, 1])),
      }
    end

    private def non_cash_benefit_types(suffix)
      {
        'Supplemental Nutrition Assistance Program (SNAP) (Previously known as Food Stamps)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { SNAP: 1 } } },
        'Special Supplemental Nutrition Program for Women, Infants, and Children (WIC)' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { WIC: 1 } } },
        'TANF Child Care Services' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { TANFChildCare: 1 } } },
        'TANF Transportation Services' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { TANFTransportation: 1 } } },
        'Other TANF-Funded Services' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { OtherTANF: 1 } } },
        'Other Source' => { hud_report_apr_clients: { "income_sources_at_#{suffix}" => { OtherBenefitsSource: 1 } } },
      }
    end

    # Assessments are only collected (and reported on) for HoH
    # Return the most_recent assessment completed for the latest enrollment
    # where the assessment occurred within the report range
    # NOTE: there _should_ always be one of these based on the enrollment_scope and client_scope
    private def latest_ce_assessment(she_enrollment, hoh_enrollment)
      range = @report.start_date .. @report.end_date
      assessments = valid_ce_assessment(she_enrollment, range).presence || valid_ce_assessment(hoh_enrollment, range)
      assessments.max_by { |a| [a.AssessmentDate, a.id] }
    end

    private def valid_ce_assessment(she, range)
      she.enrollment.assessments.select do |a|
        in_report_range = a.AssessmentDate.present? && a.AssessmentDate.between?(range.first, range.last)
        in_ce_participation_range = a.enrollment.project.participating_in_ce_on?(a.AssessmentDate)
        in_report_range && in_ce_participation_range
      end
    end

    # TODO: might want to implement something like this for latest_ce_event
    # private def valid_ce_event(she, range)
    #   she.client.source_events.select do |e|
    #     in_report_range = e.EventDate.present? && e.EventDate.between?(range.first, range.last)
    #     in_ce_participation_range = e.enrollment.project.participating_in_ce_on?(e.EventDate)
    #     in_report_range && in_ce_participation_range
    #   end
    # end

    private def first_ce_assessment_within_90_days_after_report_range(she_enrollment)
      range = @report.start_date .. @report.end_date + 90.days
      assessments = valid_ce_assessment(she_enrollment, range)
      assessments.min_by { |a| [a.AssessmentDate, a.id] }
    end

    # Returns the appropriate CE Event for the client
    # Search for [Coordinated Entry Event] (4.20) records assigned to the same head of household with a [date of event] (4.20.1) where all of the following are
    # true:
    # a. [Date of event] >= [date of assessment] from step 1
    # b. [Date of event] <= ([report end date] + 90 days)
    # c. [Date of event] < Any [dates of assessment] which are between [report end date] and ([report end date] + 90 days)
    # Refer to the example below for clarification.
    # 4. For each client, if any of the records found belong to the same [project id] (2.02.1) as the CE assessment from step 1, use the latest of those to report the
    # client in the table above.
    # 5. If, for a given client, none of the records found belong to the same [project id] as the CE assessment from step 1, use the latest of those to report the client in the table above.
    # 6. The intention of the criteria is to locate the most recent logically relevant record pertaining to the CE assessment record reported in Q9a and Q9b by giving preference to data entered by the same project.
    private def latest_ce_event(latest_she_for_client, latest_enrollment_for_hoh, latest_ce_assessment)
      # If the client doesn't have any CE events, use the HoH to look for events
      client = if latest_she_for_client.client.source_events.present?
        latest_she_for_client.client
      else
        latest_enrollment_for_hoh.client
      end
      return unless client.present?

      # 1. Determine the [date of assessment] (4.19.1) from the latest [Coordinated Entry Assessment] (4.19) for each household in the report universe as described in the report universe instructions and the determining latest assessment instructions.
      # already determined using `latest_ce_assessment`

      max_assessment_date_post_report_end_date = client.source_assessments.map(&:AssessmentDate).select do |d|
        d.present? && d.between?(@report.end_date, @report.end_date + 90.days)
      end.max

      # 2. For all source event for the client
      potential_events = client.source_events.select do |event|
        # because we are using a preload, we don't filter earlier events in the SQL, make sure they all occur
        # on or after the report start
        next false if event.EventDate <= @report.start_date
        # Everyone _should_ have a CE Assessment, but occasionally we get someone who doesn't have one
        next false if latest_ce_assessment.blank? || latest_ce_assessment.AssessmentDate.blank?

        # 2.a [Date of event] >= [date of assessment] from step 1
        after_assessment = event.EventDate >= latest_ce_assessment.AssessmentDate
        # 2.b Date of event] <= ([report end date] + 90 days)
        within_90_days_of_report_end = event.EventDate <= (@report.end_date + 90.days)
        # 2.c [Date of event] < Any [dates of assessment] which are between [report end date] and ([report end date] + 90 days)
        before_next_assessment = max_assessment_date_post_report_end_date.blank? || event.EventDate < max_assessment_date_post_report_end_date
        project_ce_participating = event.enrollment.project.participating_in_ce_on?(event.EventDate)

        after_assessment && within_90_days_of_report_end && before_next_assessment && project_ce_participating
      end
      # 3. For each client, if any of the records found belong to the same [project id] (2.02.1) as the CE assessment from step 1, use the latest of those to report the client in the table above.
      events_from_project = potential_events.select do |event|
        event.enrollment.project.id == latest_ce_assessment.enrollment.project.id
      end
      return events_from_project.max_by { |e| [e.EventDate, e.id] } if events_from_project.present?

      # 4. If, for a given client, none of the records found belong to the same [project id] (2.02.1) as the CE assessment from step 1, use the latest of those to report the client in the table above.
      potential_events.max_by { |e| [e.EventDate, e.id] }
    end

    private def apr_age_ranges
      @apr_age_ranges ||= age_ranges.select { |k, _| age_range_keys.include?(k) }
    end

    private def age_range_keys
      [
        'Under 5',
        '5-12',
        '13-17',
        '18-24',
        '25-34',
        '35-44',
        '45-54',
        '55-64',
        '65+',
        label_for(:dkptr),
        'Data Not Collected',
        'Total',
      ].freeze
    end

    def race_ethnicity_groups
      race_col = a_t[:race_multi]
      [
        {
          label: 'American Indian, Alaska Native, or Indigenous',
          cond: race_col.eq('1'),
        },
        {
          label: 'Asian or Asian American',
          cond: race_col.eq('2'),
        },
        {
          label: 'Black, African American, or African',
          cond: race_col.eq('3'),
        },
        {
          label: 'Hispanic/Latina/e/o',
          cond: race_col.eq('6'),
        },
        {
          label: 'Middle Eastern or North African',
          cond: race_col.eq('7'),
        },
        { label: 'Native Hawaiian or Pacific Islander',
          cond: race_col.eq('4') },
        {
          label: 'White',
          cond: race_col.eq('5'),
        },
        {
          label: 'At Least 1 Race and Hispanic/Latina/e/o',
          cond: race_col.matches_regexp('(\d+,){1,}').and(race_col.matches_regexp('\y6\y')),
        },
        {
          label: 'Multi-racial (does not include Hispanic/Latina/e/o)',
          cond: race_col.matches_regexp('(\d+,){1,}').and(race_col.does_not_match_regexp('\y6\y')),
        },
        {
          label: 'Unknown (Doesn’t Know, Prefers not to Answer, Data not Collected)',
          cond: race_col.in(['8', '9', '99']),
        },
      ]
    end
  end
end
