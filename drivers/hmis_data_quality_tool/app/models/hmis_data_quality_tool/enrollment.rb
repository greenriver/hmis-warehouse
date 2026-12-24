###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool
  class Enrollment < ::HudReports::ReportClientBase
    self.table_name = 'hmis_dqt_enrollments'
    include ArelHelper
    include DqConcern
    include HudReports::Util
    include HudReports::Incomes
    include HudReports::Clients
    acts_as_paranoid

    include HasPiiAttributes
    pii_attr :first_name
    pii_attr :last_name
    pii_attr :age

    HOMELESS_LIVING_SITUATIONS = HudHelper.util.homeless_situations(as: :prior)
    INSTITUTIONAL_LIVING_SITUATIONS = HudHelper.util.institutional_situations(as: :prior)
    HOUSED_LIVING_SITUATIONS = HudHelper.util.temporary_situations(as: :prior) + HudHelper.util.permanent_situations(as: :prior)
    # HUD data collection stages at which employment data is required (entry and exit).
    # Keys are stage integers used to filter EmploymentEducation records.
    # Values are lambdas that extract the corresponding event date from an enrollment,
    # used to determine whether that event falls within the report range.
    REQUIRED_EMPLOYMENT_STAGES = {
      HudHelper.util.data_collection_stage('Project entry', true) => lambda(&:EntryDate),
      HudHelper.util.data_collection_stage('Project exit', true) => ->(enrollment) { enrollment.exit&.ExitDate },
    }.freeze

    attr_accessor :report_end_date, :entry_threshold, :exit_threshold, :project_coc_codes

    has_many :hud_reports_universe_members, inverse_of: :universe_membership, class_name: 'HudReports::UniverseMember', foreign_key: :universe_membership_id
    belongs_to :client, class_name: 'GrdaWarehouse::Hud::Client', optional: true
    belongs_to :enrollment, class_name: 'GrdaWarehouse::Hud::Enrollment', optional: true
    belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource', optional: true

    def self.detail_headers
      {
        destination_client_id: { title: 'Warehouse Client ID' },
        hmis_enrollment_id: { title: 'HMIS Enrollment ID' },
        personal_id: { title: 'HMIS Personal ID' },
        first_name: { title: 'First Name' },
        last_name: { title: 'Last Name' },
        project_name: { title: 'Project Name' },
        exit_id: { title: 'HMIS Exit ID' },
        entry_date: { title: 'Entry Date' },
        move_in_date: { title: 'Move-in Date' },
        exit_date: { title: 'Exit Date' },
        age: { title: 'Reporting Age' },
        household_max_age: { title: 'Age of Oldest Household Member' },
        household_id: { title: 'Household ID' },
        head_of_household_count: { title: 'Count of Heads of Household' },
        disabling_condition: { title: 'Disabling Condition', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        living_situation: { title: 'Prior Living Situation', translator: ->(v) { "#{HudHelper.util.living_situation(v)} (#{v})" } },
        relationship_to_hoh: { title: 'Relationship to Head of Household', translator: ->(v) { "#{HudHelper.util.relationship_to_hoh(v)} (#{v})" } },
        coc_code: { title: 'Enrollment CoC' },
        destination: { title: 'Exit Destination', translator: ->(v) { "#{HudHelper.util.destination(v)} (#{v})" } },
        entry_date_entered_at: { title: 'Entry Date Added' },
        exit_date_entered_at: { title: 'Exit Date Added' },
        days_to_enter_entry_date: { title: 'Days to Add Entry Date' },
        days_to_enter_exit_date: { title: 'Days to Add Exit Date' },
        project_operating_start_date: { title: 'Project Operating Start Date' },
        project_operating_end_date: { title: 'Project Operating End Date' },
        project_type: { title: 'Project Type', translator: ->(v) { "#{HudHelper.util.project_type(v)} (#{v})" } },
        funders: { title: 'Funders', translator: ->(v) { v.map { |f| HudHelper.util.funding_source(f) }.join(', ') } },
        project_tracking_method: { title: 'Project Tracking Method', translator: ->(v) { "#{HudHelper.util.tracking_method(v || 0)} (#{v})" } },
        lot: { title: 'Length of Time in Project' },
        days_since_last_service: { title: 'Days Since Last Service' },
        ch_details_expected: { title: 'Chronic related fields (3.917) expected?' },
        health_dv_at_entry_expected: { title: 'Health and DV expected?' },
        disability_at_entry_collected: { title: 'Disabilities collected at entry?' },
        income_at_entry_expected: { title: 'Income at entry expected?' },
        income_at_annual_expected: { title: 'Income at annual assessment expected?' },
        income_at_exit_expected: { title: 'Income at exit expected?' },
        insurance_at_entry_expected: { title: 'Insurance at entry expected?' },
        insurance_at_annual_expected: { title: 'Insurance at annual expected?' },
        insurance_at_exit_expected: { title: 'Insurance at exit expected?' },
        los_under_threshold: { title: 'Length of time under threshold (3.917.2A & 2B)' },
        previous_street_es_sh: { title: 'On the night before, did you stay on the streets, ES, or SH (3.917.2C)' },
        date_to_street_essh: { title: 'Approximate start of episode (3.917.3)' },
        times_homeless_past_three_years: { title: 'Times homelessin the past 3 years (3.917.4)' },
        months_homeless_past_three_years: { title: 'Months homeless in the past 3 years (3.917.5)' },
        days_before_entry: { title: 'Days between approximate start of episode (3.917.3) and entry date' },
        enrollment_coc: { title: 'Enrollment CoC Code' },
        has_disability: { title: 'At least one disability?' },
        days_between_entry_and_create: { title: 'Days between entry date and date added to HMIS' },
        domestic_violence_victim_at_entry: { title: 'Survivor of domestic violence response at entry', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        income_from_any_source_at_entry: { title: 'Income from any source at entry', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        income_from_any_source_at_annual: { title: 'Income from any source at annual assessment', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        income_from_any_source_at_exit: { title: 'Income from any source at exit', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        cash_income_as_expected_at_entry: { title: 'Cash income reported as expected at entry' },
        cash_income_as_expected_at_annual: { title: 'Cash income reported as expected at annual assessment' },
        cash_income_as_expected_at_exit: { title: 'Cash income reported as expected at exit' },
        ncb_from_any_source_at_entry: { title: 'Non-cash benefits from any source at entry', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        ncb_from_any_source_at_annual: { title: 'Non-cash benefits from any source at annual assessment', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        ncb_from_any_source_at_exit: { title: 'Non-cash benefits from any source at exit', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        ncb_as_expected_at_entry: { title: 'Non-cash benefits as expected at entry' },
        ncb_as_expected_at_annual: { title: 'Non-cash benefits as expected at annual assessment' },
        ncb_as_expected_at_exit: { title: 'Non-cash benefits as expected at exit' },
        insurance_from_any_source_at_entry: { title: 'Insurance from any source at entry', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        insurance_from_any_source_at_annual: { title: 'Insurance from any source at annual assessment', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        insurance_from_any_source_at_exit: { title: 'Insurance from any source at exit', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        insurance_as_expected_at_entry: { title: 'Insurance as expected at entry' },
        insurance_as_expected_at_annual: { title: 'Insurance as expected at annual assessment' },
        insurance_as_expected_at_exit: { title: 'Insurance as expected at exit' },
        ch_at_entry: { title: 'Chronically Homeless at Entry' },
        enrollment_anniversary_date: { title: 'Enrollment anniversary' },
        annual_assessment_status: { title: 'Missing assessments', translator: ->(v) { v.map(&:humanize).join(', ') } },
        percent_ami: { title: 'Income as a Percent of AMI', translator: ->(v) { "#{HudHelper.util.percent_ami(v)} (#{v})" } },
        vamc_station: { title: 'VAMC Station Number' },
        veteran: { title: 'Veteran', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        hoh_veteran: { title: 'Head of Household is a Veteran' },
        hh_veteran_count: { title: 'Count of Veterans in Household' },
        target_screen_required: { title: 'Homelessness Prevention Targeting Screening is Required', translator: ->(v) { "#{HudHelper.util.no_yes(v)} (#{v})" } },
        target_screen_completed: { title: 'Homelessness Prevention Targeting Screening is Completed' },
        total_monthly_income_at_entry: { title: 'Total Monthly Income At Entry' },
        total_monthly_income_from_source_at_entry: { title: 'Total Income From Sources At Entry' },
        total_monthly_income_at_exit: { title: 'Total Monthly Income At Exit' },
        total_monthly_income_from_source_at_exit: { title: 'Total Income From Sources At Exit' },
        afghanistan_oef: { title: 'Afghanistan (Operation Enduring Freedom)', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        iraq_oif: { title: 'Iraq (Operation Iraqi Freedom)', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        iraq_ond: { title: 'Iraq (Operation New Dawn)', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        military_branch: { title: 'Military Branch', translator: ->(v) { "#{HudHelper.util.military_branch(v)} (#{v})" } },
        discharge_status: { title: 'Discharge Status', translator: ->(v) { "#{HudHelper.util.discharge_status(v)} (#{v})" } },
        employment_event_expected: { title: 'Employment event in report range?' },
        employed: { title: 'Employed', translator: ->(v) { v.nil? ? '' : "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        employment_type: { title: 'Employment Type', translator: ->(v) { v.nil? ? '' : "#{HudHelper.util.employment_type(v)} (#{v})" } },
        not_employed_reason: { title: 'Reason Not Employed', translator: ->(v) { v.nil? ? '' : "#{HudHelper.util.not_employed_reason(v)} (#{v})" } },
      }.freeze
    end

    def self.detail_headers_for_export
      return detail_headers if GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)

      detail_headers.except(:first_name, :last_name)
    end

    # Because multiple of these calculations require inspecting unrelated enrollments
    # we're going to loop over the entire enrollment scope once rather than
    # load it multiple times
    def self.calculate(report_items:, report:)
      enrollment_cache = new
      enrollment_scope(report).find_in_batches do |batch|
        intermediate = {}
        batch.each do |enrollment|
          item = enrollment_cache.report_item_fields_from_enrollment(
            report_items: report_items,
            enrollment: enrollment,
            report: report,
          )
          item.entry_threshold = report.goal_config.entry_date_entered_length
          item.exit_threshold = report.goal_config.exit_date_entered_length
          sections(report).each do |_, calc|
            section_title = calc[:title]
            intermediate[section_title] ||= { denominator: {}, invalid: {} }
            intermediate[section_title][:denominator][enrollment] = item if calc[:denominator].call(item) == true
            intermediate[section_title][:invalid][enrollment] = item if calc[:limiter].call(item) == true
          end
        end
        intermediate.each do |section_title, item_batch|
          import_intermediate!(item_batch[:denominator].values)
          report.universe("#{section_title}__denominator").add_universe_members(item_batch[:denominator]) if item_batch[:denominator].present?
          report.universe("#{section_title}__invalid").add_universe_members(item_batch[:invalid]) if item_batch[:invalid].present?

          report_items.merge!(item_batch)
        end
      end
      report_items
    end

    def self.enrollment_scope(report)
      GrdaWarehouse::Hud::Enrollment.joins(:service_history_enrollment, :client, :project).
        left_outer_joins(:exit).
        preload(
          :exit,
          :service_history_enrollment,
          :services,
          :employment_educations,
          :current_living_situations,
          :disabilities_at_entry,
          :health_and_dvs_at_entry,
          :income_benefits_at_entry,
          :income_benefits_at_exit,
          :income_benefits_annual_update,
          client: :warehouse_client_source,
          project: [:project_cocs, :funders],
        ).
        merge(report.report_scope).distinct
    end

    def self.detail_headers_for(slug, report, export:)
      slug = if sections(report).key?(slug.to_sym)
        slug
      elsif [:destination_temporary, :destination_permanent, :destination_other].include?(slug.to_sym)
        # Show destination based detail columns for the Informational destination questions
        :destination_issues
      else
        # Months homeless has the same detail columns we need for the CH questions
        :months_homeless_issues
      end

      section = sections(report)[slug.to_sym]
      header_source = if export
        detail_headers_for_export
      else
        detail_headers
      end
      headers = header_source.transform_values { |v| v.except(:translator) }
      return headers unless section

      columns = section[:detail_columns]
      return headers unless columns.present?

      headers.select { |k, _| k.in?(columns) }
    end

    # Instance method so we can take advantage of caching
    def report_item_fields_from_enrollment(report_items:, enrollment:, report:) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      # we only need to do the calculations once, the values will be the same for any enrollment,
      # no matter how many times we see it
      report_item = report_items[enrollment]
      return report_item if report_item.present?

      # To make the HudReport includes work
      @report = report
      self.report_end_date = report.filter.end_date
      range = report.filter.start..report.filter.end

      client = enrollment.client
      report_item = self.class.new(
        report_id: report.id,
        enrollment_id: enrollment.id,
      )
      report_item.client_id = client.id
      report_item.personal_id = client.PersonalID
      report_item.first_name = client.FirstName
      report_item.last_name = client.LastName
      report_item.destination_client_id = client.warehouse_client_source.destination_id
      report_item.hmis_enrollment_id = enrollment.EnrollmentID
      report_item.exit_id = enrollment.exit&.ExitID
      report_item.data_source_id = enrollment.data_source_id
      report_item.project_id = enrollment.project.id
      report_item.project_name = enrollment.project.name(report.user)
      project_type = enrollment.project.project_type
      report_item.project_type = project_type
      report_item.funders = enrollment.project.funders.map(&:Funder).reject(&:blank?).map(&:to_i)
      report_item.entry_date = enrollment.EntryDate
      report_item.move_in_date = enrollment.MoveInDate
      report_item.exit_date = enrollment.exit&.ExitDate
      enrollment_created_at = enrollment.DateCreated
      exit_created_at = enrollment.exit&.DateCreated
      report_item.entry_date_entered_at = enrollment_created_at
      report_item.exit_date_entered_at = exit_created_at
      report_item.days_to_enter_entry_date = if enrollment_created_at.present? then enrollment_created_at.to_date - enrollment.EntryDate else 0 end
      report_item.days_to_enter_exit_date = if exit_created_at.present? && enrollment.exit&.ExitDate.present? then exit_created_at.to_date - enrollment.exit.ExitDate else 0 end
      report_item.disabling_condition = enrollment.DisablingCondition
      report_item.household_id = enrollment.HouseholdID
      report_item.living_situation = enrollment.LivingSituation
      report_item.relationship_to_hoh = enrollment.RelationshipToHoH
      report_item.coc_code = enrollment.EnrollmentCoC
      report_item.destination = enrollment.exit&.Destination
      report_item.project_operating_start_date = enrollment.project.OperatingStartDate
      report_item.project_operating_end_date = enrollment.project.OperatingEndDate
      report_age_date = [enrollment.EntryDate, report.filter.start].max
      report_item.age = enrollment.client.age_on(report_age_date)
      report_item.ch_at_entry = enrollment.chronically_homeless_at_start?
      report_item.percent_ami = enrollment.PercentAMI
      report_item.vamc_station = enrollment.VAMCStation
      report_item.veteran = client.veteran_status
      report_item.afghanistan_oef = client.AfghanistanOEF
      report_item.iraq_oif = client.IraqOIF
      report_item.iraq_ond = client.IraqOND
      report_item.military_branch = client.MilitaryBranch
      report_item.discharge_status = client.DischargeStatus
      employment_education = required_employment_education_in_range(enrollment, range)
      report_item.employed = employment_education&.Employed
      report_item.employment_type = employment_education&.EmploymentType
      report_item.not_employed_reason = employment_education&.NotEmployedReason
      report_item.employment_event_expected = REQUIRED_EMPLOYMENT_STAGES.any? do |_stage, date_for|
        date = date_for.call(enrollment)
        date.present? && range.cover?(date)
      end

      # HP Targeting Criteria
      report_item.target_screen_required = enrollment.TargetScreenReqd
      report_item.target_screen_completed = hp_targeting_criteria_complete(enrollment)

      hh = report.household(enrollment.data_source_id, enrollment.HouseholdID)
      hoh = hh&.detect(&:head_of_household?) || enrollment.service_history_enrollment
      stayer = enrollment.exit&.ExitDate.blank? || enrollment.exit.ExitDate > report.filter.end

      # Annuals are expected for stayers where the HoH has been present more than a year
      # and the client in question was present on the most-recent anniversary date
      annual_expected = if annual_assessment_expected?(hoh_enrollment: hoh, enrollment: enrollment.service_history_enrollment, report_end_date: report.end_date) && stayer
        anniversary_date = anniversary_date(entry_date: hoh.first_date_in_program, report_end_date: report.end_date)
        enrollment_range = (enrollment.EntryDate .. [enrollment&.exit&.ExitDate, report.end_date].compact.min)
        enrollment_range.cover?(anniversary_date)
      end

      report_item.household_max_age = hh&.map(&:age)&.compact&.max || report_item.age
      report_item.household_min_age = hh&.map(&:age)&.compact&.min || report_item.age
      adult_or_hoh = enrollment.RelationshipToHoH == 1 || report_item.age.present? && report_item.age >= 18
      report_item.head_of_household_count = hh&.select(&:head_of_household?)&.count || 0
      report_item.household_type = household_type(report_item.household_min_age, report_item.household_max_age)

      report_item.hh_veteran_count = hh&.select(&:veteran?)&.count || 0
      report_item.hoh_veteran = hh&.any? { |hm| hm.head_of_household? && hm.veteran? }

      report_item.ch_details_expected = adult_or_hoh
      report_item.health_dv_at_entry_expected = adult_or_hoh

      report_item.income_at_entry_expected = adult_or_hoh
      report_item.income_at_annual_expected = adult_or_hoh && annual_expected
      report_item.income_at_exit_expected = adult_or_hoh && enrollment&.exit&.ExitDate.present?

      report_item.insurance_at_entry_expected = true
      report_item.insurance_at_annual_expected = annual_expected
      report_item.insurance_at_exit_expected = enrollment&.exit&.ExitDate.present?

      report_item.los_under_threshold = enrollment.LOSUnderThreshold
      report_item.date_to_street_essh = enrollment.DateToStreetESSH
      report_item.previous_street_es_sh = enrollment.PreviousStreetESSH
      report_item.times_homeless_past_three_years = enrollment.TimesHomelessPastThreeYears
      report_item.months_homeless_past_three_years = enrollment.MonthsHomelessPastThreeYears
      report_item.days_before_entry = enrollment.EntryDate - enrollment.DateToStreetESSH if enrollment.DateToStreetESSH.present?
      report_item.enrollment_coc = enrollment.EnrollmentCoC
      report_item.project_coc_codes = enrollment.project&.project_cocs&.map(&:effective_coc_code) || []
      report_item.has_disability = enrollment.disabilities_at_entry&.map(&:indefinite_and_impairs?)&.any?
      # Work around missing DateCreated.  Use today to indicate that the data quality is very bad
      report_item.days_between_entry_and_create = ([enrollment.DateCreated, Date.current].compact.min.to_date - enrollment.EntryDate).to_i

      report_item.domestic_violence_victim_at_entry = enrollment.health_and_dvs_at_entry&.first&.DomesticViolenceSurvivor

      entry_income_assessment = enrollment.income_benefits_at_entry
      annual_income_assessment = annual_assessment(enrollment, hoh.first_date_in_program)
      exit_income_assessment = enrollment.income_benefits_at_exit

      report_item.total_monthly_income_at_entry = entry_income_assessment&.TotalMonthlyIncome
      report_item.total_monthly_income_from_source_at_entry = entry_income_assessment&.all_sources_and_amounts&.sum { |_k, amount| amount || 0 }
      report_item.income_from_any_source_at_entry = entry_income_assessment&.IncomeFromAnySource
      report_item.income_from_any_source_at_annual = annual_income_assessment&.IncomeFromAnySource
      report_item.total_monthly_income_at_exit = exit_income_assessment&.TotalMonthlyIncome
      report_item.total_monthly_income_from_source_at_exit = exit_income_assessment&.all_sources_and_amounts&.sum { |_k, amount| amount || 0 }
      report_item.income_from_any_source_at_exit = exit_income_assessment&.IncomeFromAnySource

      report_item.cash_income_as_expected_at_entry = income_as_expected?(
        report_item.income_at_entry_expected,
        entry_income_assessment,
      )
      report_item.cash_income_as_expected_at_annual = income_as_expected?(
        report_item.income_at_annual_expected,
        annual_income_assessment,
      )
      report_item.cash_income_as_expected_at_exit = income_as_expected?(
        report_item.income_at_exit_expected,
        exit_income_assessment,
      )

      report_item.ncb_from_any_source_at_entry = entry_income_assessment&.BenefitsFromAnySource
      report_item.ncb_from_any_source_at_annual = annual_income_assessment&.BenefitsFromAnySource
      report_item.ncb_from_any_source_at_exit = exit_income_assessment&.BenefitsFromAnySource

      report_item.ncb_as_expected_at_entry = ncb_as_expected?(
        report_item.income_at_entry_expected,
        entry_income_assessment,
      )
      report_item.ncb_as_expected_at_annual = ncb_as_expected?(
        report_item.income_at_annual_expected,
        annual_income_assessment,
      )
      report_item.ncb_as_expected_at_exit = ncb_as_expected?(
        report_item.income_at_exit_expected,
        exit_income_assessment,
      )

      report_item.insurance_from_any_source_at_entry = entry_income_assessment&.InsuranceFromAnySource
      report_item.insurance_from_any_source_at_annual = annual_income_assessment&.InsuranceFromAnySource
      report_item.insurance_from_any_source_at_exit = exit_income_assessment&.InsuranceFromAnySource

      report_item.insurance_as_expected_at_entry = insurance_as_expected?(
        report_item.insurance_at_entry_expected,
        entry_income_assessment,
      )
      report_item.insurance_as_expected_at_annual = insurance_as_expected?(
        report_item.insurance_at_annual_expected,
        annual_income_assessment,
      )
      report_item.insurance_as_expected_at_exit = insurance_as_expected?(
        report_item.insurance_at_exit_expected,
        exit_income_assessment,
      )

      report_item.annual_expected = annual_expected
      report_item.enrollment_anniversary_date = anniversary_date(entry_date: hoh.first_date_in_program, report_end_date: report.end_date) if annual_expected
      report_item.annual_assessment_status = annual_assessment_complete(enrollment, hoh.first_date_in_program) if annual_expected

      # NOTE: we exclude HIV/AIDS from this calculation as it may not be asked everywhere
      # A missing DisabilityType is skipped too, matching the SQL in Disability.not_hiv
      non_hiv_disabilities = enrollment.disabilities_at_entry.reject { |d| d.DisabilityType.nil? || d.hiv? }
      collected_responses = HudHelper.util.disability_responses.keys - [99]
      report_item.disability_at_entry_collected = non_hiv_disabilities.all? { |d| d.DisabilityResponse.in?(collected_responses) }

      max_date = [report.filter.end, Date.current].min
      en_services = enrollment.services&.select { |s| s.DateProvided.present? && s.DateProvided <= max_date }
      en_cls = enrollment.current_living_situations&.select { |s| s.InformationDate.present? && s.InformationDate <= max_date }

      lot = if project_type.in?(HudHelper.util.project_type_number_from_code(:es_nbn))
        # count services <= min of report end and current date
        en_services.select(&:bed_night?)&.count || 0
      else
        # count dates between entry and min of report end, current_date, exit_date
        max_date = [enrollment.exit&.ExitDate, report.filter.end, Date.current].compact.min
        (max_date - enrollment.EntryDate).to_i
      end
      report_item.lot = lot
      end_date = [enrollment.exit&.ExitDate, report.filter.end, Date.current].compact.min
      max_service = if project_type.in?(HudHelper.util.project_type_number_from_code(:es_nbn))
        # most recent service, or start date if no service
        en_services.max_by(&:DateProvided)&.DateProvided || enrollment.EntryDate
      elsif enrollment.project.project_type_to_use.in?(HudHelper.util.project_type_number_from_code(:so))
        # HUD 4.12 collects Current Living Situation only for heads of household and adults.
        last_cls_date = en_cls.max_by(&:InformationDate)&.InformationDate
        unless self.class.hoh_or_adult?(report_item)
          hoh_date = report.hoh_last_cls_date(enrollment.data_source_id, enrollment.HouseholdID)
          last_cls_date = [last_cls_date, [hoh_date, enrollment.EntryDate].max].compact.max if hoh_date
        end
        last_cls_date || enrollment.EntryDate
      else
        # min of exit date, report end, current date
        end_date
      end
      # count the days between the end of the earlier of the reporting end date or exit date and the most-recent service or the entry date
      report_item.days_since_last_service = (end_date - max_service).to_i
      report_item
    end

    # Employment/Education required at Project Start and Project Exit (HUD-VASH, RHY, SSVF, GPD).
    # Pull most recent entry or exit record within range.
    private def required_employment_education_in_range(enrollment, range)
      enrollment.employment_educations.select do |ee|
        REQUIRED_EMPLOYMENT_STAGES.key?(ee.DataCollectionStage) &&
          ee.InformationDate.present? &&
          range.cover?(ee.InformationDate)
      end.max_by(&:InformationDate)
    end

    private def hp_targeting_criteria_complete(enrollment)
      # V7 HP Targeting Criteria in https://files.hudexchange.info/resources/documents/HMIS-Data-Dictionary-2024.pdf
      valid_yes_no_missing_options = HudHelper.util.yes_no_missing_options.keys - [99]
      return true unless (HudHelper.util.time_to_housing_losses.keys - [99]).include?(enrollment.TimeToHousingLoss) # V7.A
      return true unless (HudHelper.util.annual_percent_amis.keys - [99]).include?(enrollment.AnnualPercentAMI) # V7.B
      return true unless (HudHelper.util.literal_homeless_histories.keys - [99]).include?(enrollment.LiteralHomelessHistory) # V7.C
      return true unless valid_yes_no_missing_options.include?(enrollment.ClientLeaseholder) # V7.D
      return true unless valid_yes_no_missing_options.include?(enrollment.HOHLeaseholder) # V7.E
      return true unless valid_yes_no_missing_options.include?(enrollment.SubsidyAtRisk) # V7.F
      return true unless (HudHelper.util.eviction_histories.keys - [99]).include?(enrollment.EvictionHistory) # V7.G
      return true unless valid_yes_no_missing_options.include?(enrollment.CriminalRecord) # V7.H
      return true unless (HudHelper.util.incarcerated_adults.keys - [99]).include?(enrollment.IncarceratedAdult) # V7.I
      return true unless valid_yes_no_missing_options.include?(enrollment.PrisonDischarge) # V7.J
      return true unless valid_yes_no_missing_options.include?(enrollment.SexOffender) # V7.K
      return true unless valid_yes_no_missing_options.include?(enrollment.DisabledHoH) # V7.L
      return true unless valid_yes_no_missing_options.include?(enrollment.CurrentPregnant) # V7.M
      return true unless valid_yes_no_missing_options.include?(enrollment.SingleParent) # V7.N
      return true unless (HudHelper.util.dependent_under_6_options.keys - [99]).include?(enrollment.DependentUnder6) # V7.O
      return true unless valid_yes_no_missing_options.include?(enrollment.HH5Plus) # V7.P
      return true unless valid_yes_no_missing_options.include?(enrollment.CoCPrioritized) # V7.Q

      return false if enrollment.HPScreeningScore.blank? # V7.R
      return false if enrollment.ThresholdScore.blank? # V7.S

      # HP Targeting Criteria is complete
      true
    end

    private def annual_assessment_complete(enrollment, hoh_first_date_in_program)
      # IncomeBenefits is always required
      [].tap do |missing|
        missing << :income_benefits unless annual_assessment(enrollment, hoh_first_date_in_program, assessment_relation: :income_benefits_annual_update)

        # # CoC PSH projects require HealthAndDV
        # Unable to identify source for this requirement
        # if enrollment.project.continuum_project && enrollment.project.project_type_to_use == 3 # PSH
        #   missing << :health_and_dvs unless annual_assessment(enrollment, hoh_first_date_in_program, assessment_relation: :health_and_dvs_annual_update)
        # end

        # TODO: HOPWA requires a disabilities type 8
      end
    end

    private def household_type(min_age, max_age)
      return 'Unknown' if min_age.blank? || max_age.blank?
      return 'Adult Only' if min_age >= 18
      return 'Child Only' if max_age < 18

      'Adult and Child'
    end

    private def income_as_expected?(expected, assessment)
      return true unless expected
      return false if assessment.blank?

      valid = true
      assessment.all_sources_and_responses.each do |k, response|
        amount = assessment.all_sources_and_amounts[k]
        return false if response == 1 && ! amount.to_i.positive?
        return false if response&.zero? && amount.to_i.positive?
      end
      valid
    end

    private def ncb_as_expected?(expected, assessment)
      return true unless expected
      return false if assessment.blank?

      any_source = assessment.BenefitsFromAnySource
      # It's ok to not know or refuse
      return true if any_source.in?([8, 9])

      responses = assessment.values_at(*assessment.class::NON_CASH_BENEFIT_TYPES)
      any_yes = responses.include?(1)
      # Said Yes, and had one (as expected)
      return true if any_source == 1 && any_yes
      # Said No, and didn't have any (as expected)
      return true if any_source&.zero? && ! any_yes

      # Either said Yes and had none, or said No and had some, or some other random numbers
      false
    end

    private def insurance_as_expected?(expected, assessment)
      return true unless expected
      return false if assessment.blank?

      any_source = assessment.InsuranceFromAnySource
      # It's ok to not know or refuse
      return true if any_source.in?([8, 9])

      responses = assessment.values_at(*assessment.class::INSURANCE_TYPES)
      any_yes = responses.include?(1)
      # Said Yes, and had one (as expected)
      return true if any_source == 1 && any_yes
      # Said No, and didn't have any (as expected)
      return true if any_source&.zero? && ! any_yes

      # Either said Yes and had none, or said No and had some, or some other random numbers
      false
    end

    def self.adult?(item)
      item.age.present? && item.age >= 18
    end

    def self.hoh_or_adult?(item)
      adult?(item) || hoh?(item)
    end

    def self.hoh?(item)
      item.relationship_to_hoh == 1
    end

    def self.rrh_sso_only?(item)
      return false unless item.project_type == 13 # RRH project type
      return false unless item.enrollment&.project.present?

      item.enrollment.project.rrh_sso_only?
    end

    # Determines if the enrollment is an SSO project with the 'VA: Grant Per Diem - Case Management/Housing Retention' funder
    # @param item [HmisDataQualityTool::Enrollment]
    # @return [Boolean] true if the enrollment is an SSO project with the 'VA: Grant Per Diem - Case Management/Housing Retention' funder
    def self.sso_with_gpd_cm_hr_funder?(item)
      return false unless item.project_type == 6 # SSO project type
      return false unless item.funders.present?

      item.funders.include?(45) # VA: GPD Case Management/Housing Retention
    end

    # Determines if the enrollment is in a Pay for Success project (project type 7 with Funder 35)
    # @param item [HmisDataQualityTool::Enrollment]
    # @return [Boolean] true if the enrollment is in a Pay for Success project
    def self.pay_for_success_project?(item)
      return false unless item.project_type == 7 # Other project type
      return false unless item.enrollment.present?

      item.enrollment&.project&.pay_for_success?
    end

    def self.requires_move_in_date?(item)
      return false unless hoh?(item)

      in_ph_and_not_rrh_sso = HudHelper.util.residential_project_type_numbers_by_code[:ph].include?(item.project_type) && ! rrh_sso_only?(item)
      # SSO project with the 'VA: Grant Per Diem - Case Management/Housing Retention' funder
      sso_with_gpd_cm_hr = sso_with_gpd_cm_hr_funder?(item)
      pay_for_success = pay_for_success_project?(item)
      in_ph_and_not_rrh_sso || sso_with_gpd_cm_hr || pay_for_success
    end

    def self.chronic_denominator?(item)
      return false unless hoh_or_adult?(item) && HudHelper.util.residential_project_type_ids.include?(item.project_type)
      # required for HoH and Adults in ES, SO, SH
      return true if HudHelper.util.chronic_project_types.include?(item.project_type)

      return true if item.living_situation.in?(HOMELESS_LIVING_SITUATIONS)
      return true if item.living_situation.in?(INSTITUTIONAL_LIVING_SITUATIONS) && item.los_under_threshold == 1 && item.previous_street_es_sh == 1
      return true if item.living_situation.in?(HOUSED_LIVING_SITUATIONS) && item.los_under_threshold == 1 && item.previous_street_es_sh == 1

      false
    end

    def self.default_detail_columns
      [
        :destination_client_id,
        :hmis_enrollment_id,
        :personal_id,
        :first_name,
        :last_name,
        :household_id,
        :project_name,
        :exit_id,
        :entry_date,
        :move_in_date,
        :exit_date,
        :age,
      ]
    end

    def self.sections(report) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      {
        disabling_condition_issues: {
          title: 'Disabling Condition',
          description: 'Disabling condition is an invalid value',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :disabling_condition,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            ! HudHelper.util.no_yes_reasons_for_missing_data_options.key?(item.disabling_condition)
          },
        },
        hoh_validation_issues: {
          title: 'Relationship to Head of Household',
          description: 'Relationship to head of household is an invalid value',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            ! HudHelper.util.relationships_to_hoh.key?(item.relationship_to_hoh)
          },
        },
        living_situation_issues: {
          title: 'Prior Living Situation',
          description: 'Prior living situation is an invalid value',
          required_for: 'Adults and HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :living_situation,
          ],
          denominator: ->(item) { hoh_or_adult?(item) },
          limiter: ->(item) {
            return false unless hoh_or_adult?(item)
            return false if item.living_situation.blank?

            ! (HudHelper.util.valid_prior_living_situations - [99]).include?(item.living_situation)
          },
        },
        exit_date_issues: {
          title: 'Exit Before Entry',
          description: 'Enrollment exit date must occur after entry date for residential projects, and on or after for all others',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            return false unless item.exit_date.present?
            return item.exit_date <= item.entry_date if HudHelper.util.residential_project_type_ids.include?(item.project_type)

            item.exit_date < item.entry_date
          },
        },
        destination_issues: {
          title: 'Destination',
          description: 'Destination is an invalid value',
          required_for: 'Adults and HoH at Exit',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :destination,
          ],
          denominator: ->(item) {
            return false unless item.exit_date.present?

            hoh_or_adult?(item)
          },
          limiter: ->(item) {
            return false unless hoh_or_adult?(item)
            return false unless item.exit_date.present?

            ! HudHelper.util.valid_destinations.key?(item.destination)
          },
        },
        unaccompanied_youth_issues: {
          title: 'Unaccompanied Youth < 12 Years Old',
          description: 'Youth under 12 are generally expected to be accompanied.  The presence of an unaccompanied youth under 12 may indicate an issue with household data collection',
          required_for: 'Children under 12',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :household_max_age,
          ],
          denominator: ->(item) {
            return false if item.age.blank? || item.age > 12

            true
          },
          limiter: ->(item) {
            item.household_max_age.present? && item.household_max_age < 12
          },
        },
        no_hoh_issues: {
          title: 'No Head of Household',
          description: 'Every household must have exactly one head of household',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :head_of_household_count,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            item.head_of_household_count.zero?
          },
        },
        multiple_hoh_issues: {
          title: 'Multiple Heads of Household',
          description: 'Every household must have exactly one head of household',
          required_for: 'HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :head_of_household_count,
          ],
          denominator: ->(item) { hoh?(item) },
          limiter: ->(item) {
            hoh?(item) && item.head_of_household_count > 1
          },
        },
        hoh_client_location_issues: {
          title: 'Head of Household is Missing Enrollment CoC',
          description: 'Enrollment CoC is missing, invalid or doesn\'t match the project\'s CoC',
          required_for: 'HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :enrollment_coc,
          ],
          denominator: ->(item) { hoh?(item) },
          limiter: ->(item) {
            # Only HoH
            return false unless hoh?(item)
            # Must have an Enrollment CoC
            return true if item.enrollment_coc.blank?
            # Must be a known CoC
            return true unless HudHelper.util.valid_coc?(item.enrollment_coc)
            # If the project doesn't have a CoC, then we don't know if the enrollment CoC is in the right place
            # so just ignore it
            return false if item.project_coc_codes.blank?

            # If the enrollment CoC doesn't match a project CoC
            ! item.enrollment_coc.in?(item.project_coc_codes)
          },
        },
        hoh_income_percent_ami: {
          title: 'Head of Household is Missing Income as a Percent of AMI',
          description: 'Income as a Percent of AMI is missing or not collected',
          required_for: 'HoH in HP/RRH or SSVF/HOPWA-funded programs',
          detail_columns: default_detail_columns + [
            :percent_ami,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['HUD: HOPWA'],
            ].flatten
            in_project_types = [
              HudHelper.util.performance_reporting[:rrh],
              HudHelper.util.performance_reporting[:prevention],
            ].flatten.include?(item.project_type)

            # Only hohs that include the above funder(s) and project type(s)
            hoh?(item) && in_project_types && (funding_sources & item.funders).any?
          },
          limiter: ->(item) {
            return false unless hoh?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['HUD: HOPWA'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:rrh],
              HudHelper.util.performance_reporting[:prevention],
            ].flatten.include?(item.project_type)

            ! (HudHelper.util.percent_amis.keys - [99]).include?(item.percent_ami)
          },
        },
        hp_targeting_criteria: {
          title: 'Head of Household is Missing HP Targeting Criteria',
          description: 'HP Targeting Criteria is missing or not collected',
          required_for: 'HoH in HP',
          detail_columns: default_detail_columns + [
            :target_screen_required,
            :target_screen_completed,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            in_project_types = [
              HudHelper.util.performance_reporting[:prevention],
            ].flatten.include?(item.project_type)

            # Only hohs that include the above funder(s) and project type(s)
            hoh?(item) && in_project_types && (funding_sources & item.funders).any?
          },
          limiter: ->(item) {
            return false unless hoh?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:prevention],
            ].flatten.include?(item.project_type)

            # Screening Required flag is missing
            return true unless (HudHelper.util.yes_no_missing_options.keys - [99]).include?(item.target_screen_required)
            # Screening is not required
            return false if item.target_screen_required == 0

            !item.target_screen_completed
          },
        },
        # V6 VAMC Station Number — FY2026 VA Data Guide
        # Required (R) for: SSVF RRH, SSVF HP, all HCHV, all GPD projects.
        # Applies to HoH only: "VAMCStation Should not be null when RelationshipToHoH = 1"
        # Note: HP project type is currently excluded from this check — see follow-up issue.
        vamc_station: {
          title: 'VAMC Station Number is Missing',
          description: 'VAMC Station Number is missing or not collected',
          required_for: 'HoH in ES (E/E), TH, PSH, SO, SH, PH-Housing Only, and RRH',
          detail_columns: default_detail_columns + [
            :vamc_station,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
              HudHelper.util.funder_components['VA: CRS Contract Residential Services'],
              HudHelper.util.funder_components['VA: Community Contract Safe Haven'],
            ].flatten
            in_project_types = [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            # VA Data Guide: "VAMCStation Should not be null when RelationshipToHoH = 1"
            # Non-HoH household members (including veterans) are not required to have a VAMC station.
            hoh?(item) && in_project_types && (funding_sources & item.funders).any?
          },
          limiter: ->(item) {
            # HoHs
            return false unless hoh?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
              HudHelper.util.funder_components['VA: CRS Contract Residential Services'],
              HudHelper.util.funder_components['VA: Community Contract Safe Haven'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            # normalize station numbers that can be converted to integers
            vamc_number = item.vamc_station
            vamc_number = vamc_number.to_i if Integer(vamc_number, exception: false).present?
            ! (HudHelper.util.vamc_station_numbers.keys - [99]).include?(vamc_number)
          },
        },
        homeless_living_situation_issues: {
          title: 'HP - Homeless Prior Living Situation',
          description: 'Adults in Homeless Prevention should not be indicating they are homeless prior immediately prior to entry.',
          required_for: 'Adults in HP at entry',
          detail_columns: default_detail_columns + [
            :living_situation,
          ],
          denominator: ->(item) { adult?(item) && HudHelper.util.performance_reporting[:prevention].include?(item.project_type) },
          limiter: ->(item) {
            return false unless adult?(item)
            return false unless HudHelper.util.performance_reporting[:prevention].include?(item.project_type)

            HOMELESS_LIVING_SITUATIONS.include?(item.living_situation)
          },
        },
        non_homeless_living_situation_issues: {
          title: 'RRH - Non-Homeless Prior Living Situation',
          description: 'Adults entering RRH must indicate they were homeless prior to entry. Clients may be flagged as errors in this category when transferring from a TH to an RRH project. Since TH is not classified as a homeless prior living situation, these flags occur but should be disregarded for Joint TH/RRH projects.',
          required_for: 'Adults in RRH at entry',
          detail_columns: default_detail_columns + [
            :living_situation,
          ],
          denominator: ->(item) { adult?(item) && HudHelper.util.performance_reporting[:rrh].include?(item.project_type) },
          limiter: ->(item) {
            return false unless adult?(item)
            return false unless HudHelper.util.performance_reporting[:rrh].include?(item.project_type)

            ! HOMELESS_LIVING_SITUATIONS.include?(item.living_situation)
          },
        },
        total_monthly_income_at_entry: {
          title: 'Total Monthly Income at Entry',
          description: 'Total Monthly Income at entry matches Income from Any Source at entry',
          required_for: 'Adults',
          detail_columns: default_detail_columns + [
            :income_from_any_source_at_entry,
            :total_monthly_income_at_entry,
          ],
          denominator: ->(item) { item.income_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_entry_expected == true

            has_any_source_of_income_at_entry = item.income_from_any_source_at_entry.present? && item.income_from_any_source_at_entry == 1
            has_monthly_income_at_entry = item.total_monthly_income_at_entry.present? && item.total_monthly_income_at_entry > 0

            has_any_source_of_income_at_entry != has_monthly_income_at_entry
          },
        },
        income_source_amounts_match_total_at_entry: {
          title: 'Total Monthly Income Matches Sources at Entry',
          description: 'Total monthly income matches the sum of the sourced income at entry',
          required_for: 'Adults',
          detail_columns: default_detail_columns + [
            :income_from_any_source_at_entry,
            :total_monthly_income_at_entry,
            :total_monthly_income_from_source_at_entry,
          ],
          denominator: ->(item) { adult?(item) },
          limiter: ->(item) {
            return false unless adult?(item)

            total_monthly_income = item.total_monthly_income_at_entry || 0
            source_income = item.total_monthly_income_from_source_at_entry || 0
            total_monthly_income != source_income
          },
        },
        total_monthly_income_at_exit: {
          title: 'Total Monthly Income at Exit',
          description: 'Total Monthly Income at exit matches Income from Any Source at exit',
          required_for: 'Adults',
          detail_columns: default_detail_columns + [
            :income_from_any_source_at_exit,
            :total_monthly_income_at_exit,
          ],
          denominator: ->(item) { item.income_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_exit_expected == true

            has_any_source_of_income_at_exit = item.income_from_any_source_at_exit.present? && item.income_from_any_source_at_exit == 1
            has_monthly_income_at_exit = item.total_monthly_income_at_exit.present? && item.total_monthly_income_at_exit > 0

            # any source at exit XOR reported monthly income at exit
            has_any_source_of_income_at_exit ^ has_monthly_income_at_exit
          },
        },
        income_source_amounts_match_total_at_exit: {
          title: 'Total Monthly Income Matches Sources at Exit',
          description: 'Total monthly income matches the sum of the sourced income at exit',
          required_for: 'Adults',
          detail_columns: default_detail_columns + [
            :income_from_any_source_at_exit,
            :total_monthly_income_at_exit,
            :total_monthly_income_from_source_at_exit,
          ],
          denominator: ->(item) { adult?(item) },
          limiter: ->(item) {
            return false unless adult?(item)

            total_monthly_income = item.total_monthly_income_at_exit || 0
            source_income = item.total_monthly_income_from_source_at_exit || 0
            total_monthly_income != source_income
          },
        },
        no_veteran_in_household: {
          title: 'No Veteran in Household',
          description: 'No member of the household is a veteran',
          required_for: 'Household',
          detail_columns: default_detail_columns + [
            :hh_veteran_count,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            # Only items with funders intersecting the above funding source(s)
            (funding_sources & item.funders).any?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            item.hh_veteran_count.zero?
          },
        },
        hoh_not_veteran: {
          title: 'Head of Household is not a Veteran',
          description: 'The Head of Household is is not a veteran',
          required_for: 'Household',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            # Only items with funders intersecting the above funding source(s)
            (funding_sources & item.funders).any?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # The hoh_veteran column is an integer, but is being assigned as a boolean. We need to avoid checking
            # the value as if it were a boolean (e.g. `return !item.hoh_veteran`). Instead, we need to check the integer value.

            # Only items specifically flagged as having a veteran HoH should pass this DQ check, so we need to flag any value in
            # the hoh_veteran column that is not a 1. This will include items with a nil for hoh_veteran.

            item.hoh_veteran != 1
          },
        },
        future_entry_date_issues: {
          title: 'Future Entry Date',
          description: 'Entry is in the future',
          required_for: 'All',
          detail_columns: default_detail_columns,
          denominator: ->(_item) { true },
          limiter: ->(item) {
            item.entry_date.present? && item.entry_date > Date.current
          },
        },
        future_exit_date_issues: {
          title: 'Future Exit Date',
          description: 'Exit is in the future',
          required_for: 'All',
          detail_columns: default_detail_columns,
          denominator: ->(_item) { true },
          limiter: ->(item) {
            item.exit_date.present? && item.exit_date > Date.current
          },
        },
        lot_es_90_issues: {
          title: 'Possible Missed Exit - ES, Time in Enrollment 90 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in emergency shelter, these clients have been in shelter 90 days or more',
          required_for: 'All in ES',
          detail_columns: default_detail_columns + [
            :project_type,
            :lot,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.lot >= 90 && HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          es_stay_length: 90,
        },
        lot_es_180_issues: {
          title: 'Possible Missed Exit - ES, Time in Enrollment 180 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in emergency shelter, these clients have been in shelter 180 days or more',
          required_for: 'All in ES',
          detail_columns: default_detail_columns + [
            :project_type,
            :lot,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.lot >= 180 && HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          es_stay_length: 180,
        },
        lot_es_365_issues: {
          title: 'Possible Missed Exit - ES, Time in Enrollment 365 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in emergency shelter, these clients have been in shelter 365 days or more',
          required_for: 'All in ES',
          detail_columns: default_detail_columns + [
            :project_type,
            :lot,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.lot >= 365 && HudHelper.util.residential_project_type_numbers_by_code[:es].include?(item.project_type)
          },
          es_stay_length: 365,
        },
        days_since_last_service_es_90_issues: {
          title: 'Possible Missed Exit - ES NbN, No Service in 90 Days or More',
          description: 'There is an expectation that clients will be exited from night-by-night emergency shelter if they haven\'t been seen, these clients have not been in shelter for 90 days or more',
          required_for: 'All in ES NbN',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?
            return false unless HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)

            item.days_since_last_service >= 90
          },
          es_missed_exit_length: 90,
        },
        days_since_last_service_es_180_issues: {
          title: 'Possible Missed Exit - ES NbN, No Service in 180 Days or More',
          description: 'There is an expectation that clients will be exited from night-by-night emergency shelter if they haven\'t been seen, these clients have not been in shelter for 180 days or more',
          required_for: 'All in ES',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?
            return false unless HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)

            item.days_since_last_service >= 180
          },
          es_missed_exit_length: 180,
        },
        days_since_last_service_es_365_issues: {
          title: 'Possible Missed Exit - ES NbN, No Service in 365 Days or More',
          description: 'There is an expectation that clients will be exited from night-by-night emergency shelter if they haven\'t been seen, these clients have not been in shelter for 365 days or more',
          required_for: 'All in ES',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?
            return false unless HudHelper.util.residential_project_type_numbers_by_code[:es_nbn].include?(item.project_type)

            item.days_since_last_service >= 365
          },
          es_missed_exit_length: 365,
        },
        days_since_last_service_so_90_issues: {
          title: 'Possible Missed Exit - SO, Time in Enrollment 90 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in street outreach, these clients have been in street outreach with no current living situation collected for 90 days or more. For household members who are not the head of household and are under 18 or of unknown age, the head of household\'s most recent current living situation also counts.',
          required_for: 'All in SO',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.days_since_last_service >= 90 && HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          so_missed_exit_length: 90,
        },
        days_since_last_service_so_180_issues: {
          title: 'Possible Missed Exit - SO, Time in Enrollment 180 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in street outreach, these clients have been in street outreach with no current living situation collected for 180 days or more. For household members who are not the head of household and are under 18 or of unknown age, the head of household\'s most recent current living situation also counts.',
          required_for: 'All in SO',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.days_since_last_service >= 180 && HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          so_missed_exit_length: 180,
        },
        days_since_last_service_so_365_issues: {
          title: 'Possible Missed Exit - SO, Time in Enrollment 365 Days or More',
          description: 'There is an expectation that clients will not stay indefinitely in street outreach, these clients have been in street outreach with no current living situation collected for 365 days or more. For household members who are not the head of household and are under 18 or of unknown age, the head of household\'s most recent current living situation also counts.',
          required_for: 'All in SO',
          detail_columns: default_detail_columns + [
            :project_type,
            :days_since_last_service,
          ],
          denominator: ->(item) {
            HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          limiter: ->(item) {
            return false if item.exit_date.present?

            item.days_since_last_service >= 365 && HudHelper.util.residential_project_type_numbers_by_code[:so].include?(item.project_type)
          },
          so_missed_exit_length: 365,
        },
        days_in_ph_prior_to_move_in_90_issues: {
          title: 'Possible Missed Move In Date, Time in Enrollment 90 Days or More',
          description: 'There is an expectation that clients will eventually move into housing, these clients have been without a move-in date 90 days ore more, or have an invalid move-in date ',
          required_for: 'HoH in PH (excluding RRH-SSO), SSO with VA: GPD CM/HR, and Pay for Success projects',
          detail_columns: default_detail_columns + [
            :project_type,
            :funders,
            :relationship_to_hoh,
            :lot,
          ],
          denominator: ->(item) {
            HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
          },
          limiter: ->(item) {
            return false unless hoh?(item)
            return false if HmisDataQualityTool::Enrollment.rrh_sso_only?(item)
            return false unless HmisDataQualityTool::Enrollment.requires_move_in_date?(item)

            return false if item.move_in_date.present? && item.move_in_date >= item.entry_date && (item.exit_date.blank? || item.move_in_date <= item.exit_date)

            item.lot >= 90
          },
          ph_missed_exit_length: 90,
        },
        days_in_ph_prior_to_move_in_180_issues: {
          title: 'Possible Missed Move In Date, Time in Enrollment 180 Days or More',
          description: 'There is an expectation that clients will eventually move into housing, these clients have been without a move-in date 180 days ore more, or have an invalid move-in date',
          required_for: 'HoH in PH (excluding RRH-SSO), SSO with VA: GPD CM/HR, and Pay for Success projects',
          detail_columns: default_detail_columns + [
            :project_type,
            :funders,
            :relationship_to_hoh,
            :lot,
          ],
          denominator: ->(item) {
            HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
          },
          limiter: ->(item) {
            return false unless hoh?(item)
            return false if HmisDataQualityTool::Enrollment.rrh_sso_only?(item)
            return false unless HmisDataQualityTool::Enrollment.requires_move_in_date?(item)

            return false if item.move_in_date.present? && item.move_in_date >= item.entry_date && (item.exit_date.blank? || item.move_in_date <= item.exit_date)

            item.lot >= 180
          },
          ph_missed_exit_length: 180,
        },
        days_in_ph_prior_to_move_in_365_issues: {
          title: 'Possible Missed Move In Date, Time in Enrollment 365 Days or More',
          description: 'There is an expectation that clients will eventually move into housing, these clients have been without a move-in date 365 days or more, or have an invalid move-in date',
          required_for: 'HoH in PH (excluding RRH-SSO), SSO with VA: GPD CM/HR, and Pay for Success projects',
          detail_columns: default_detail_columns + [
            :project_type,
            :funders,
            :relationship_to_hoh,
            :lot,
          ],
          denominator: ->(item) {
            HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
          },
          limiter: ->(item) {
            return false unless hoh?(item)
            return false if HmisDataQualityTool::Enrollment.rrh_sso_only?(item)
            return false unless HmisDataQualityTool::Enrollment.requires_move_in_date?(item)

            return false if item.move_in_date.present? && item.move_in_date >= item.entry_date && (item.exit_date.blank? || item.move_in_date <= item.exit_date)

            item.lot >= 365
          },
          ph_missed_exit_length: 365,
        },
        move_in_prior_to_start_issues: {
          title: 'Move-In Before Entry Date',
          description: 'Move-in date must be on or after the entry date, only checked for PH projects, SSO with VA: GPD CM/HR, and Pay for Success projects',
          required_for: 'HoH in PH (excluding RRH-SSO), SSO with VA: GPD CM/HR, and Pay for Success projects',
          detail_columns: default_detail_columns + [
            :project_type,
            :funders,
            :relationship_to_hoh,
          ],
          denominator: ->(item) {
            HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
          },
          limiter: ->(item) {
            return false unless hoh?(item)
            return false if HmisDataQualityTool::Enrollment.rrh_sso_only?(item)
            return false unless HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
            return false if item.move_in_date.blank?

            item.move_in_date < item.entry_date
          },
        },
        move_in_post_exit_issues: {
          title: 'Move-In After Exit Date',
          description: 'Move-in date must be on or before the exit date, only checked for PH projects, SSO with VA: GPD CM/HR, and Pay for Success projects',
          required_for: 'HoH in PH (excluding RRH-SSO), SSO with VA: GPD CM/HR, and Pay for Success projects',
          detail_columns: default_detail_columns + [
            :project_type,
            :funders,
            :relationship_to_hoh,
          ],
          denominator: ->(item) {
            HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
          },
          limiter: ->(item) {
            return false unless hoh?(item)
            return false if HmisDataQualityTool::Enrollment.rrh_sso_only?(item)
            return false unless HmisDataQualityTool::Enrollment.requires_move_in_date?(item)
            return false if item.move_in_date.blank? || item.exit_date.blank?

            item.move_in_date > item.exit_date
          },
        },
        enrollment_outside_project_operating_dates_issues: {
          title: 'Enrollment Active Outside of Project Operating Dates',
          description: 'Entry and exit dates must occur while a project is in operation',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :project_type,
            :project_operating_start_date,
            :project_operating_end_date,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            start_date = item.project_operating_start_date || '2000-01-01'.to_date
            end_date = item.project_operating_end_date || Date.current
            entry_date_in_range = item.entry_date.between?(start_date, end_date)
            exit_date_blank_or_in_range = item.exit_date.blank? || item.exit_date.between?(start_date, end_date)
            # if either occurs outside of the range, flag the enrollment
            ! entry_date_in_range || ! exit_date_blank_or_in_range
          },
        },
        dv_at_entry: {
          title: 'Survivor of Domestic Violence',
          description: 'DV data at entry is not "Data not collected" (99) or blank',
          required_for: 'Adults and HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :domestic_violence_victim_at_entry,
          ],
          denominator: ->(item) { hoh_or_adult?(item) },
          limiter: ->(item) {
            return false unless hoh_or_adult?(item)

            item.domestic_violence_victim_at_entry.blank? || item.domestic_violence_victim_at_entry == 99
          },
        },
        income_from_any_source_at_entry: {
          title: 'Income From Any Source at Entry',
          description: 'Income from any source at entry is not "Data not collected" (99) or blank',
          required_for: 'Adults and HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_entry_expected,
            :income_from_any_source_at_entry,
          ],
          denominator: ->(item) { item.income_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_entry_expected == true

            item.income_from_any_source_at_entry.blank? || item.income_from_any_source_at_entry == 99
          },
        },
        income_from_any_source_at_annual: {
          title: 'Income From Any Source at Annual Assessment',
          description: 'Income from any source at annual assessment is not "Data not collected" (99) or blank',
          required_for: 'Adults and HoH staying longer than 1 year',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_annual_expected,
            :income_from_any_source_at_annual,
          ],
          denominator: ->(item) { item.income_at_annual_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_annual_expected == true

            item.income_from_any_source_at_annual.blank? || item.income_from_any_source_at_annual == 99
          },
        },
        income_from_any_source_at_exit: {
          title: 'Income From Any Source at Exit',
          description: 'Income from any source at exit is not "Data not collected" (99) or blank',
          required_for: 'Adults and HoH exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_exit_expected,
            :income_from_any_source_at_exit,
          ],
          denominator: ->(item) { item.income_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_exit_expected == true

            item.income_from_any_source_at_exit.blank? || item.income_from_any_source_at_exit == 99
          },
        },
        insurance_from_any_source_at_entry: {
          title: 'Insurance From Any Source at Entry',
          description: 'Insurance from any source at entry is not "Data not collected" (99) or blank',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_entry_expected,
            :insurance_from_any_source_at_entry,
          ],
          denominator: ->(item) { item.insurance_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_entry_expected == true

            item.insurance_from_any_source_at_entry.blank? || item.insurance_from_any_source_at_entry == 99
          },
        },
        insurance_from_any_source_at_annual: {
          title: 'Insurance From Any Source at Annual Assessment',
          description: 'Insurance from any source at annual assessment is not "Data not collected" (99) or blank',
          required_for: 'All staying longer than 1 year',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_annual_expected,
            :insurance_from_any_source_at_annual,
          ],
          denominator: ->(item) { item.insurance_at_annual_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_annual_expected == true

            item.insurance_from_any_source_at_annual.blank? || item.insurance_from_any_source_at_annual == 99
          },
        },
        insurance_from_any_source_at_exit: {
          title: 'Insurance From Any Source at Exit',
          description: 'Insurance from any source at exit is not "Data not collected" (99) or blank',
          required_for: 'All exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_exit_expected,
            :insurance_from_any_source_at_exit,
          ],
          denominator: ->(item) { item.insurance_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_exit_expected == true

            item.insurance_from_any_source_at_exit.blank? || item.insurance_from_any_source_at_exit == 99
          },
        },
        cash_income_as_expected_at_entry: {
          title: 'Cash Income Matches Expected Value at Entry',
          description: 'Cash Income from any source at entry is yes, but no cash income sources are identified, or cash income from any source is no, but cash income sources are identified, or cash income information is missing.',
          required_for: 'Adults and HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_entry_expected,
            :cash_income_as_expected_at_entry,
          ],
          denominator: ->(item) { item.income_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_entry_expected == true

            ! item.cash_income_as_expected_at_entry
          },
        },
        cash_income_as_expected_at_annual: {
          title: 'Cash Income Matches Expected Value at Annual Assessment',
          description: 'Cash Income from any source at annual assessment is yes, but no cash income sources are identified, or cash income from any source is no, but cash income sources are identified, or cash income information is missing.',
          required_for: 'Adults and HoH staying longer than 1 year',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_annual_expected,
            :cash_income_as_expected_at_annual,
          ],
          denominator: ->(item) { item.income_at_annual_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_annual_expected == true

            ! item.cash_income_as_expected_at_annual
          },
        },
        cash_income_as_expected_at_exit: {
          title: 'Cash Income Matches Expected Value at Exit',
          description: 'Cash Income from any source at exit is yes, but no cash income sources are identified, or cash income from any source is no, but cash income sources are identified, or cash income information is missing.',
          required_for: 'Adults and HoH exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_exit_expected,
            :cash_income_as_expected_at_exit,
          ],
          denominator: ->(item) { item.income_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_exit_expected == true

            ! item.cash_income_as_expected_at_exit
          },
        },
        ncb_as_expected_at_entry: {
          title: 'Non-Cash Benefits Matches Expected Value at Entry',
          description: 'Non-cash benefits from any source at entry is yes, but no Non-cash benefit sources are identified, or Non-cash benefit from any source is no, but Non-cash benefit sources are identified, or Non-cash benefit information is missing.',
          required_for: 'Adults and HoH',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_entry_expected,
            :ncb_as_expected_at_entry,
          ],
          denominator: ->(item) { item.income_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_entry_expected == true

            ! item.ncb_as_expected_at_entry
          },
        },
        ncb_as_expected_at_annual: {
          title: 'Non-Cash Benefits Matches Expected Value at Annual Assessment',
          description: 'Non-cash benefits from any source at annual assessment is yes, but no Non-cash benefit sources are identified, or Non-cash benefit from any source is no, but Non-cash benefit sources are identified, or Non-cash benefit information is missing.',
          required_for: 'Adults and HoH staying longer than 1 year',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_annual_expected,
            :ncb_as_expected_at_annual,
          ],
          denominator: ->(item) { item.income_at_annual_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_annual_expected == true

            ! item.ncb_as_expected_at_annual
          },
        },
        ncb_as_expected_at_exit: {
          title: 'Non-Cash Benefits Matches Expected Value at Exit',
          description: 'Non-cash benefits from any source at exit is yes, but no Non-cash benefit sources are identified, or Non-cash benefit from any source is no, but Non-cash benefit sources are identified, or Non-cash benefit information is missing.',
          required_for: 'Adults and HoH exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :income_at_exit_expected,
            :ncb_as_expected_at_exit,
          ],
          denominator: ->(item) { item.income_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.income_at_exit_expected == true

            ! item.ncb_as_expected_at_exit
          },
        },
        insurance_as_expected_at_entry: {
          title: 'Insurance Matches Expected Value at Entry',
          description: 'Insurance from any source at entry is yes, but no insurance sources are identified, or insurance from any source is no, but insurance sources are identified, or insurance information is missing.',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_entry_expected,
            :insurance_as_expected_at_entry,
          ],
          denominator: ->(item) { item.insurance_at_entry_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_entry_expected == true

            ! item.insurance_as_expected_at_entry
          },
        },
        insurance_as_expected_at_annual: {
          title: 'Insurance Matches Expected Value at Annual Assessment',
          description: 'Insurance from any source at annual assessment is yes, but no insurance sources are identified, or insurance from any source is no, but insurance sources are identified, or insurance information is missing.',
          required_for: 'All staying longer than 1 year',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_annual_expected,
            :insurance_as_expected_at_annual,
          ],
          denominator: ->(item) { item.insurance_at_annual_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_annual_expected == true

            ! item.insurance_as_expected_at_annual
          },
        },
        insurance_as_expected_at_exit: {
          title: 'Insurance Matches Expected Value at Exit',
          description: 'Insurance from any source at exit is yes, but no insurance sources are identified, or insurance from any source is no, but insurance sources are identified, or insurance information is missing.',
          required_for: 'All exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :insurance_at_exit_expected,
            :insurance_as_expected_at_exit,
          ],
          denominator: ->(item) { item.insurance_at_exit_expected == true },
          limiter: ->(item) {
            return false unless item.insurance_at_exit_expected == true

            ! item.insurance_as_expected_at_exit
          },
        },
        disability_at_entry_collected: {
          title: 'Disability at entry',
          description: 'At least one of the disabilities collected at entry were missing or "Data not collected" (99).',
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :disability_at_entry_collected,
            :disabling_condition,
            :has_disability,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) { ! item.disability_at_entry_collected },
        },
        date_to_street_issues: {
          title: 'Approximate Date Homeless',
          description: 'Approximate Date Homeless (Date to Street ES SH 3.917.3) is required in some situations',
          required_for: 'Adults and HoH in ES, SH, SO, TH, or PH, further restricted by prior living situation and project type',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :living_situation,
            :date_to_street_essh,
            :previous_street_es_sh,
            :los_under_threshold,
            :times_homeless_past_three_years,
            :months_homeless_past_three_years,
            :days_before_entry,
          ],
          denominator: ->(item) {
            chronic_denominator?(item)
          },
          limiter: ->(item) {
            return false unless chronic_denominator?(item)

            item.date_to_street_essh.blank?
          },
        },
        times_homeless_issues: {
          title: 'Number Times Homeless',
          description: 'The number of times someone was previously homeless is required in some situations.',
          required_for: 'Adults and HoH in ES, SH, SO, TH, or PH, further restricted by prior living situation and project type',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :date_to_street_essh,
            :previous_street_es_sh,
            :los_under_threshold,
            :times_homeless_past_three_years,
            :months_homeless_past_three_years,
            :days_before_entry,
          ],
          denominator: ->(item) {
            chronic_denominator?(item)
          },
          limiter: ->(item) {
            return false unless chronic_denominator?(item)

            item.times_homeless_past_three_years.blank? || item.times_homeless_past_three_years == 99
          },
        },
        months_homeless_issues: {
          title: 'Number of Months Homeless',
          description: 'The number of months someone was previously homeless is required in some situations.',
          required_for: 'Adults and HoH in ES, SH, SO, TH, or PH, further restricted by prior living situation and project type',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :date_to_street_essh,
            :previous_street_es_sh,
            :los_under_threshold,
            :times_homeless_past_three_years,
            :months_homeless_past_three_years,
            :days_before_entry,
          ],
          denominator: ->(item) {
            chronic_denominator?(item)
          },
          limiter: ->(item) {
            return false unless chronic_denominator?(item)

            item.months_homeless_past_three_years.blank? || item.months_homeless_past_three_years == 99
          },
        },
        entry_date_entry_issues: {
          title: 'Time for Record Entry of Entry Date',
          description: "Timely data entry is critical to ensuring data accuracy and completeness, valid records were added to HMIS within #{report.goal_config.entry_date_entered_length} days.",
          required_for: 'All',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :entry_date_entered_at,
            :days_to_enter_entry_date,
          ],
          denominator: ->(_item) {
            true
          },
          limiter: ->(item) {
            item.entry_date_entered_at.present? && item.days_to_enter_entry_date > item.entry_threshold
          },
        },
        exit_date_entry_issues: {
          title: 'Time for Record Entry of Exit Date',
          description: "Timely data entry is critical to ensuring data accuracy and completeness, valid records were added to HMIS within #{report.goal_config.exit_date_entered_length} days.",
          required_for: 'All exiting during report range',
          detail_columns: default_detail_columns + [
            :relationship_to_hoh,
            :exit_date_entered_at,
            :days_to_enter_exit_date,
          ],
          denominator: ->(item) {
            item.exit_date.present?
          },
          limiter: ->(item) {
            return false unless item.exit_date.present?

            item.days_to_enter_exit_date.present? && item.days_to_enter_exit_date > item.exit_threshold
          },
        },
        annual_assessment_issues: {
          title: 'Incomplete Annual Assessments',
          description: 'The head of household is missing one or more required annual assessment',
          required_for: 'HoH',
          detail_columns: default_detail_columns + [
            :enrollment_anniversary_date,
            :annual_assessment_status,
          ],
          denominator: ->(item) { hoh?(item) && item.annual_expected? },
          limiter: ->(item) { hoh?(item) && item.annual_expected? && item.annual_assessment_status.present? },
        },
        afghanistan_oef: {
          title: 'Afghanistan (Operation Enduring Freedom)',
          description: 'Afghanistan (OEF) is "Data not collected" (99) or blank for veterans',
          required_for: 'Veterans',
          detail_columns: default_detail_columns + [
            :veteran,
            :afghanistan_oef,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten

            # Only veterans that include the above funder(s)
            item.veteran == 1 && ! (funding_sources & item.funders).empty?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false if (funding_sources & item.funders).empty?

            # Must be a veteran
            return false unless item.veteran == 1

            ! (HudHelper.util.yes_no_missing_options.keys - [99]).include?(item.afghanistan_oef)
          },
        },
        iraq_oif: {
          title: 'Iraq (Operation Iraqi Freedom)',
          description: 'Iraq (OIF) is "Data not collected" (99) or blank for veterans',
          required_for: 'Veterans',
          detail_columns: default_detail_columns + [
            :veteran,
            :iraq_oif,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten

            # Only veterans that include the above funder(s)
            item.veteran == 1 && ! (funding_sources & item.funders).empty?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false if (funding_sources & item.funders).empty?

            # Must be a veteran
            return false unless item.veteran == 1

            ! (HudHelper.util.yes_no_missing_options.keys - [99]).include?(item.iraq_oif)
          },
        },
        iraq_ond: {
          title: 'Iraq (Operation New Dawn)',
          description: 'Iraq (OND) is "Data not collected" (99) or blank for veterans',
          required_for: 'Veterans',
          detail_columns: default_detail_columns + [
            :veteran,
            :iraq_ond,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten

            # Only veterans that include the above funder(s)
            item.veteran == 1 && ! (funding_sources & item.funders).empty?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false if (funding_sources & item.funders).empty?

            # Must be a veteran
            return false unless item.veteran == 1

            ! (HudHelper.util.yes_no_missing_options.keys - [99]).include?(item.iraq_ond)
          },
        },
        military_branch: {
          title: 'Military Branch',
          description: 'Military Branch is "Data not collected" (99) or blank for veterans',
          required_for: 'Veterans',
          detail_columns: default_detail_columns + [
            :veteran,
            :military_branch,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten

            # Only veterans that include the above funder(s)
            item.veteran == 1 && ! (funding_sources & item.funders).empty?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false if (funding_sources & item.funders).empty?

            # Must be a veteran
            return false unless item.veteran == 1

            ! (HudHelper.util.military_branches.keys - [99]).include?(item.military_branch)
          },
        },
        discharge_status: {
          title: 'Discharge Status',
          description: 'Discharge Status is "Data not collected" (99) or blank for veterans',
          required_for: 'Veterans',
          detail_columns: default_detail_columns + [
            :veteran,
            :discharge_status,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten

            # Only veterans that include the above funder(s)
            item.veteran == 1 && ! (funding_sources & item.funders).empty?
          },
          limiter: ->(item) {
            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['VA: SSVF'],
            ].flatten
            return false if (funding_sources & item.funders).empty?

            # Must be a veteran
            return false unless item.veteran == 1

            ! (HudHelper.util.discharge_statuses.keys - [99]).include?(item.discharge_status)
          },
        },
        employed: {
          title: 'Employed',
          description: 'Employed Status is "Data not collected" (99) or blank',
          required_for: 'Adults with an entry or exit in the report range',
          detail_columns: default_detail_columns + [
            :employment_event_expected,
            :employed,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten

            in_project_types = [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            # Only adults that include the above funder(s) and project type(s), with an in-range entry or exit
            adult?(item) && in_project_types && (funding_sources & item.funders).any? && item.employment_event_expected != false
          },
          limiter: ->(item) {
            return false if item.employment_event_expected == false
            return false unless adult?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            ! (HudHelper.util.yes_no_missing_options.keys - [99]).include?(item.employed)
          },
        },
        employment_type_matches_status: {
          title: 'Employment Type Matches Employment Status',
          description: 'Employment status and employment type do not match expected results',
          required_for: 'Adults with an entry or exit in the report range',
          detail_columns: default_detail_columns + [
            :employment_event_expected,
            :employed,
            :employment_type,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten

            in_project_types = [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            # Only adults that include the above funder(s) and project type(s), with an in-range entry or exit
            adult?(item) && in_project_types && (funding_sources & item.funders).any? && item.employment_event_expected != false
          },
          limiter: ->(item) {
            return false if item.employment_event_expected == false
            return false unless adult?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            is_employed = item.employed == 1
            has_employment_type = ! (item.employment_type.blank? || item.employment_type == 99)

            is_employed != has_employment_type
          },
        },
        not_employed_reason_matches_status: {
          title: 'Reason Not Employed Matches Employment Status',
          description: 'Employment status and reason not employed do not match expected results',
          required_for: 'Adults with an entry or exit in the report range',
          detail_columns: default_detail_columns + [
            :employment_event_expected,
            :employed,
            :not_employed_reason,
          ],
          denominator: ->(item) {
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten

            in_project_types = [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            # Only adults that include the above funder(s) and project type(s), with an in-range entry or exit
            adult?(item) && in_project_types && (funding_sources & item.funders).any? && item.employment_event_expected != false
          },
          limiter: ->(item) {
            return false if item.employment_event_expected == false
            return false unless adult?(item)

            # Limit to items with intersecting funders below
            funding_sources = [
              HudHelper.util.funder_components['HUD: HUD-VASH'],
              HudHelper.util.funder_components['HHS: RHY'],
              HudHelper.util.funder_components['VA: SSVF'],
              HudHelper.util.funder_components['VA: GPD'],
            ].flatten
            return false unless (funding_sources & item.funders).any?

            # Limit to items with project types below
            return false unless [
              HudHelper.util.performance_reporting[:es_entry_exit],
              HudHelper.util.performance_reporting[:th],
              HudHelper.util.performance_reporting[:psh],
              HudHelper.util.performance_reporting[:so],
              HudHelper.util.performance_reporting[:sh],
              HudHelper.util.performance_reporting[:oph],
              HudHelper.util.performance_reporting[:prevention],
              HudHelper.util.performance_reporting[:rrh],
            ].flatten.include?(item.project_type)

            is_not_employed = item.employed == 0
            has_unemployed_reason = ! (item.not_employed_reason.blank? || item.not_employed_reason == 99)

            is_not_employed != has_unemployed_reason
          },
        },
      }.freeze
    end
  end
end
