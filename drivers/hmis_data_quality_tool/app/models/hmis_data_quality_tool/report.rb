###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool
  class Report < HudReports::ReportInstance
    include Filter::ControlSections
    include Filter::FilterScopes
    include Reporting::Status
    include Rails.application.routes.url_helpers
    include ActionView::Helpers::NumberHelper
    include ArelHelper

    # The only household member values the report reads. Keeping these instead of
    # ServiceHistoryEnrollment records avoids holding every client and enrollment for the whole run.
    HouseholdMember = Data.define(:age, :head_of_household, :veteran, :first_date_in_program) do
      alias_method :head_of_household?, :head_of_household
      alias_method :veteran?, :veteran
      # HudReports::Clients#annual_assessment_expected? reads entry_date, as on ServiceHistoryEnrollment
      alias_method :entry_date, :first_date_in_program
    end

    belongs_to :user, optional: true
    has_many :clients
    has_many :enrollments
    has_many :assessments
    has_many :events
    has_many :services
    has_many :current_living_situations
    has_many :inventories

    after_initialize :filter
    alias_attribute :result_cache, :build_for_questions

    # NOTE: this differs from viewable_by which looks at the report definitions
    # HUD report instances share one table and are identified by report_name, not the STI type column
    scope :visible_to, ->(user) do
      scope = where(report_name: untranslated_title)
      return scope if user.can_view_all_reports?
      return scope.where(user_id: user.id) if user.can_view_assigned_reports?

      none
    end

    scope :diet, -> do
      select(column_names - ['build_for_questions', 'remaining_questions'])
    end

    scope :ordered, -> do
      order(updated_at: :desc)
    end

    def run_and_save!
      start
      begin
        populate_universe
      rescue Exception => e
        update(state: 'Failed', failed_at: Time.current)
        raise e
      end
      # Invalidate the cache so we can re-run
      uncache!
      # Run results to cache them for later
      self.class.find(id).results
      complete
    end

    def start
      # A retry clears the failure left by the previous attempt
      update(started_at: Time.current, state: 'Started', failed_at: nil)
    end

    def complete
      update(completed_at: Time.current, state: 'Completed')
    end

    def describe_filter_as_html(keys = nil, inline: false, limited: true)
      keys ||= [
        :project_type_codes,
        :project_ids,
        :organization_ids,
        :project_group_ids,
        :data_source_ids,
        :funder_ids,
        :funder_others,
      ]
      filter.describe_filter_as_html(keys, inline: inline, limited: limited)
    end

    def describe_filter(keys = nil)
      keys ||= [
        :project_type_codes,
        :project_ids,
        :organization_ids,
        :project_group_ids,
        :data_source_ids,
        :funder_ids,
        :funder_others,
      ]
      filter.describe_filter(keys)
    end

    def known_params
      [
        :start,
        :end,
        :coc_codes,
        :project_type_codes,
        :project_ids,
        :organization_ids,
        :project_group_ids,
        :data_source_ids,
        :funder_ids,
        :funder_others,
        :default_project_type_codes,
      ]
    end

    def filter=(filter_object)
      self.options = filter_object.to_h
      # force reset the filter cache
      @filter = nil
      @effective_project_ids = nil
      filter
    end

    def filter
      @filter ||= begin
        f = ::Filters::HudFilterBase.new(
          user_id: user_id,
          enforce_one_year_range: false,
          require_service_during_range: false,
        )
        f.update(options.with_indifferent_access.merge(enforce_one_year_range: false, require_service_during_range: false)) if options.present?
        f
      end
    end

    # The filter re-queries on every call, so keep the ids for per-client checks
    def effective_project_ids
      @effective_project_ids ||= filter.effective_project_ids.to_set
    end

    private def coc_code
      if filter.coc_codes.count == 1
        filter.coc_codes.first
      else
        :default
      end
    end

    # The goal config will reflect the CoC if only one CoC was chosen, otherwise we'll use the default.
    def goal_config
      @goal_config ||= HmisDataQualityTool::Goal.for_coc(coc_code)
    end

    # for compatibility with HudReport Logic
    def start_date
      @start_date ||= filter.start
    end

    def end_date
      @end_date ||= filter.end
    end

    def self.viewable_by(user)
      GrdaWarehouse::WarehouseReports::ReportDefinition.where(url: url).
        viewable_by(user).exists?
    end

    def self.url
      'hmis_data_quality_tool/warehouse_reports/reports'
    end

    def policy_class
      GrdaWarehouse::AuthPolicies::HmisDataQualityToolReportPolicy
    end

    def url
      hmis_data_quality_tool_warehouse_reports_report_url(host: ENV.fetch('FQDN'), id: id, protocol: 'https')
    end

    def show_path
      hmis_data_quality_tool_warehouse_reports_report_path(self)
    end

    def index_path
      hmis_data_quality_tool_warehouse_reports_reports_path
    end

    def self.untranslated_title
      'HMIS Data Quality Tool'
    end

    def title
      Translation.translate(self.class.untranslated_title)
    end

    def description
      Translation.translate('A tool to track data quality across HMIS data used in HUD reports.')
    end

    def multiple_project_types?
      true
    end

    def project_type_ids
      HudHelper.util.performance_reporting.values.flatten
    end

    def default_project_type_codes
      HudHelper.util.performance_reporting.keys
    end

    private def build_control_sections
      # ensure filter has been set
      filter
      [
        build_funding_section,
        build_hoh_control_section,
      ]
    end

    def report_path_array
      [
        :hmis_data_quality_tool,
        :warehouse_reports,
        :reports,
      ]
    end

    def report_scope_source
      GrdaWarehouse::ServiceHistoryEnrollment.entry
    end

    # @return filtered scope
    # NOTE: you'll need to apply a date range filter in the sub-classes that merge this in
    def report_scope
      # To maintain functionality with HudFilterBase
      filter.project_ids = filter.effective_project_ids
      scope = report_scope_source
      scope = filter_for_range(scope)
      # Only apply CoC Code filter to the projects, we need to include
      # clients with enrollment CoC in the wrong CoC so we can identify them
      filter.apply(scope, except: [:filter_for_enrollment_cocs])
    end

    def can_see_client_details?(user)
      user.can_access_some_version_of_clients?
    end

    # The project whose PII policy applies to each client in the report, as {destination_client_id => project_id}.
    # Picks the way DqConcern#project_id_for_policy does: the client's lowest-id project the user can
    # view clients in (:can_view_clients), otherwise the client's lowest-id project.
    # Name permission is not considered when picking: if the picked project denies names, they are
    # redacted even when another of the client's projects would allow them.
    # @param user [User]
    def policy_project_ids_by_destination_client(user:)
      viewable_project_ids = user.viewable_project_ids(:can_view_clients).to_set
      client_project_pairs = enrollments.
        distinct.
        order(:destination_client_id, :project_id).
        pluck(:destination_client_id, :project_id)
      project_ids_by_client = client_project_pairs.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }

      project_ids_by_client.transform_values do |project_ids|
        project_ids.detect { |project_id| viewable_project_ids.include?(project_id) } || project_ids.first
      end
    end

    # {project_id => name}, as the viewing user may see it, for items that display a project name.
    # Deleted projects are included so reports run before a deletion still show their names.
    def project_names_for(items:, user:)
      return {} unless items.first&.class&.detail_headers&.key?(:project_name)

      project_ids = items.map(&:project_id).compact.uniq
      user.policy_context.preload_project_dependencies(project_ids)
      GrdaWarehouse::Hud::Project.with_deleted.where(id: project_ids).to_h { |project| [project.id, project.name(user)] }
    end

    # Projects outside the report are redacted unless the user can report on them.
    def overlap_details_lookup(items:, user:)
      entries = items.flat_map { |item| item.try(:overlap_entries) || [] }
      in_report_ids, outside_ids = overlap_project_ids_by_location(entries)
      projects = overlap_projects(in_report_ids | outside_ids, user)
      real_name_ids = real_name_project_ids(projects, in_report_ids: in_report_ids, outside_ids: outside_ids, user: user)

      OverlapDetailsLookup.new(
        project_names: projects.to_h do |project|
          [project.id, real_name_ids.include?(project.id) ? project.name(user) : HmisDataQualityTool::Client::REDACTED_PROJECT_NAME]
        end,
        real_name_project_ids: real_name_ids,
        identifiers: overlap_enrollment_identifiers(entries.map { |en| en['id'] }.compact.uniq),
      )
    end

    private def overlap_project_ids_by_location(entries)
      outside, inside = entries.partition { |en| en['outside_report'] }
      [inside.map { |en| en['project_id'] }.compact.to_set, outside.map { |en| en['project_id'] }.compact.to_set]
    end

    private def overlap_projects(project_ids, user)
      return [] if project_ids.empty?

      user.policy_context.preload_project_dependencies(project_ids.to_a)
      GrdaWarehouse::Hud::Project.where(id: project_ids.to_a).to_a
    end

    # The one place that decides which projects are redacted: all except existing projects in the report
    # and projects outside it that the user can report on. A confidential project in this set has its
    # name masked by Project#name, but its enrollment identifiers and data source are still shown.
    private def real_name_project_ids(projects, in_report_ids:, outside_ids:, user:)
      existing_ids = projects.map(&:id).to_set
      reportable_ids = if outside_ids.empty?
        Set.new
      else
        # Project.viewable_by resolves access for both ACL and legacy users; confidential projects are
        # kept in scope so Project#name can apply the user's confidential-name access.
        GrdaWarehouse::Hud::Project.
          viewable_by(user, confidential_scope_limiter: :all, permission: :can_view_assigned_reports).
          where(id: outside_ids.to_a).
          pluck(:id).to_set
      end
      existing_ids & (in_report_ids | reportable_ids)
    end

    # Deleted enrollments are included so reports run before a deletion still show their identifiers.
    private def overlap_enrollment_identifiers(enrollment_ids)
      return {} if enrollment_ids.empty?

      rows = GrdaWarehouse::Hud::Enrollment.with_deleted.
        where(id: enrollment_ids).
        pluck(:id, :PersonalID, :EnrollmentID, :data_source_id)
      data_source_names = GrdaWarehouse::DataSource.with_deleted.
        where(id: rows.map(&:last).uniq).
        pluck(:id, :name).to_h
      rows.to_h do |id, personal_id, enrollment_id, data_source_id|
        [id, { personal_id: personal_id, hmis_enrollment_id: enrollment_id, data_source: data_source_names[data_source_id] }]
      end
    end

    def pivot_details
      @pivot_details ||= OpenStruct.new.tap do |struct|
        struct.groups = results.each_with_object({}) do |result, groups|
          next if result.category == 'Inventory'

          item_class = result.item_class.constantize
          groups[result.category] ||= {}
          groups[result.category][result.slug.to_sym] = item_class
        end
        struct.lookup = (
          # NOTE: anything added here must have personal_id and data_source_id columns
          # or some views will break
          Client.sections(self).map { |k, v| [k, v[:title]] } +
            Enrollment.sections(self).map { |k, v| [k, v[:title]] } +
            CurrentLivingSituation.sections(self).map { |k, v| [k, v[:title]] }
        ).to_h

        struct.flags = {}.tap do |flags|
          struct.groups.values.map(&:keys).flatten.each do |key|
            question_name = "#{struct.lookup[key]}__invalid"
            flags[struct.lookup[key]] = universe(question_name).members.pluck(:personal_id, :data_source_id)
          end
        end

        struct.clients_with_flags = struct.flags.values.flatten(1).uniq
      end
    end

    private def populate_universe
      report_clients = clients.map { |c| [c.client_id, c] }.to_h
      Client.calculate(report_items: report_clients, report: self)
      report_enrollments = enrollments.map { |e| [e.enrollment_id, e] }.to_h
      Enrollment.calculate(report_items: report_enrollments, report: self)
      report_inventories = inventories.map { |i| [i.inventory_id, i] }.to_h
      Inventory.calculate(report_items: report_inventories, report: self)
      report_current_living_situations = current_living_situations.map { |e| [e.current_living_situation_id, e] }.to_h
      CurrentLivingSituation.calculate(report_items: report_current_living_situations, report: self)
    end

    def household(data_source_id, household_id)
      return unless household_id.present?

      @household ||= {}.tap do |households|
        GrdaWarehouse::Hud::Enrollment.joins(:service_history_enrollment).
          preload(:client, service_history_enrollment: :client).
          merge(report_scope).distinct.
          where.not(HouseholdID: nil).
          find_each do |enrollment|
            report_age_date = [enrollment.EntryDate, filter.start].max
            key = household_key(enrollment.data_source_id, enrollment.HouseholdID)
            households[key] ||= []
            she = enrollment.service_history_enrollment
            next unless enrollment.client.present?

            # The destination client, which is missing if it was soft-deleted
            destination_client = she.client
            households[key] << HouseholdMember.new(
              # Make sure the age reflects the reporting age
              age: enrollment.client.age_on(report_age_date),
              head_of_household: she.head_of_household,
              veteran: destination_client&.veteran? || false,
              first_date_in_program: she.first_date_in_program,
            )
          end
      end
      @household[household_key(data_source_id, household_id)]
    end

    # Latest HoH CLS date per data source and HouseholdID, limited to report_scope and capped at the report end.
    def hoh_last_cls_date(data_source_id, household_id)
      return unless household_id.present?

      @hoh_last_cls_date ||= GrdaWarehouse::Hud::Enrollment.
        joins(:service_history_enrollment, :current_living_situations).
        merge(report_scope).
        heads_of_households.
        where.not(HouseholdID: nil).
        where(cls_t[:InformationDate].lteq([filter.end, Date.current].min)).
        group(e_t[:data_source_id], e_t[:HouseholdID]).
        maximum(cls_t[:InformationDate]).
        transform_keys { |ds_id, hh_id| household_key(ds_id, hh_id) }
      @hoh_last_cls_date[household_key(data_source_id, household_id)]
    end

    private def household_key(data_source_id, household_id)
      "#{data_source_id}*#{household_id}"
    end

    def known_keys
      results.map(&:title) + ch_keys
    end

    private def ch_keys
      [
        'client_ch_most_recent',
        'client_ch_any',
        'enrollment_any_ch',
        'average_days_before_entry',
        'destination_temporary',
        'destination_permanent',
        'destination_other',
      ].freeze
    end

    def result_from_key(key)
      return results.detect { |r| r.title == key } unless key.to_s.in?(ch_keys)

      slug = key.to_sym
      # CH calculations are done live
      case key.to_s
      when 'client_ch_most_recent'
        title = 'Most-Recent Enrollment Chronic at Entry'
        item_class = Client
      when 'client_ch_any'
        title = 'Any Enrollment Chronic at Entry'
        item_class = Client
      when 'enrollment_any_ch'
        title = 'Total Enrollments Chronic at Entry'
        # Months homeless has the same detail columns we need
        slug = :months_homeless_issues
        item_class = Enrollment
      when 'average_days_before_entry'
        title = 'Average Days Homeless Before Entry'
        item_class = Enrollment
      when 'destination_temporary'
        title = 'Temporary Destination'
        item_class = Enrollment
      when 'destination_permanent'
        title = 'Permanent Destination'
        item_class = Enrollment
      when 'destination_other'
        title = 'Other Destination'
        item_class = Enrollment
      end
      OpenStruct.new(
        title: title,
        description: '',
        required_for: '',
        category: 'Informational',
        invalid_count: 0,
        total: 0,
        percent_invalid: 0,
        percent_valid: 0,
        item_class: item_class.name,
        # detail_columns: item_class.detail_headers_for(slug, self),
        slug: slug,
        key: key,
        projects: {},
        project_types: {},
      )
    end

    def items_for(key)
      return universe("#{key}__invalid").universe_members.preload(universe_membership: [:enrollment, :client, :data_source]).map(&:universe_membership) unless key.to_s.in?(ch_keys)

      # CH calculations are done live
      scope = case key.to_s
      when 'client_ch_most_recent'
        clients.where(ch_at_most_recent_entry: true)
      when 'client_ch_any'
        clients.where(ch_at_any_entry: true)
      when 'enrollment_any_ch'
        enrollments.where(ch_at_entry: true)
      when 'average_days_before_entry'
        enrollments.where.not(days_before_entry: nil)
      when 'destination_temporary'
        enrollments.where(destination: ::HudHelper.util.temporary_destinations)
      when 'destination_permanent'
        enrollments.where(destination: ::HudHelper.util.permanent_destinations)
      when 'destination_other'
        enrollments.where(destination: ::HudHelper.util.other_destinations)
      end
      scope.preload(:enrollment, :client, :data_source)
      # Client objects don't have an :enrollment association, only Enrollment objects do
      if scope.klass == Client
        scope.preload(:client, :data_source)
      else
        scope.preload(:enrollment, :client, :data_source)
      end
    end

    def destination_percent(category)
      # All exits
      denominator = enrollments.where.not(exit_date: nil).count
      # Exits in category (destination_temporary, destination_other, or destination_permanent)
      numerator = items_for(category.to_s).count

      return 100 if denominator.zero?
      return 0 if numerator.zero?

      percent(denominator, numerator)
    end

    def average_days_before_entry
      count = items_for('average_days_before_entry').count
      sum = items_for('average_days_before_entry').sum(:days_before_entry)

      return 0 if count.zero?

      (sum / count.to_f).round
    end

    def average_days_to_enter_entry_date
      count = enrollments.count
      sum = enrollments.sum(:days_to_enter_entry_date)

      return 0 if count.zero?

      (sum / count.to_f).round
    end

    def average_days_to_enter_exit_date
      # Only count enrollments with an exit date
      scope = enrollments.where.not(exit_date: nil)
      count = scope.count
      sum = scope.sum(:days_to_enter_exit_date)

      return 0 if count.zero?

      (sum / count.to_f).round
    end

    def average_time_to_enter_date(date_type)
      days = 0
      goal = 0
      label = ''
      case date_type
      when :entry
        days = average_days_to_enter_entry_date
        goal = timeliness_entry_goal
        label = 'Days to Record Entry'
      when :exit
        days = average_days_to_enter_exit_date
        goal = timeliness_exit_goal
        label = 'Days to Record Exit'
      else
        raise 'Unknown date type'
      end
      # these need to be padded front and back for chart js to correctly show the goal
      labels = ['', label, '']
      goal = [goal, goal, goal]
      {
        labels: labels,
        data: {
          'Goal' => goal,
          'Average' => [0, days, 0],
        },
      }
    end

    def timeliness_entry_goal
      goal_config.entry_date_entered_length # days
    end

    def timeliness_exit_goal
      goal_config.exit_date_entered_length # days
    end

    def show_entry_timeliness?
      return @show_entry_timeliness if instance_variable_defined?(:@show_entry_timeliness)

      @show_entry_timeliness = results.any? { |r| r.slug.to_s == 'entry_date_entry_issues' }
    end

    def show_exit_timeliness?
      return @show_exit_timeliness if instance_variable_defined?(:@show_exit_timeliness)

      @show_exit_timeliness = results.any? { |r| r.slug == 'exit_date_entry_issues' }
    end

    def time_in_enrollment_chart
      data = {}
      [
        :es,
        :so,
        :ph,
      ].each do |project_type_slug|
        next unless any_enrollments_in_type?(project_type_slug)

        data[project_type_slug.upcase] = [
          enrollments_of_length(0..30, project_type_slug),
          enrollments_of_length(31..180, project_type_slug),
          enrollments_of_length(181..364, project_type_slug),
          enrollments_of_length(365.., project_type_slug),
        ]
      end
      {
        labels: ['1 month or less', '1 to 6 months', '6 to 12 months', '12 months or greater'],
        data: data,
        ranges: {
          '1 month or less' => '0..30',
          '1 to 6 months' => '31..180',
          '6 to 12 months' => '181..364',
          '12 months or greater' => '365..Infinity',
        },
      }
    end

    def any_enrollments_in_type?(project_type_slug)
      project_types = HudHelper.util.residential_project_type_numbers_by_code[project_type_slug]
      enrollments.where(project_type: project_types).exists?
    end

    def average_time_in_project_type(project_type_slug)
      project_types = HudHelper.util.residential_project_type_numbers_by_code[project_type_slug]
      scope = enrollments.where(project_type: project_types)
      scope = scope.where(move_in_date: nil) if project_type_slug == :ph
      count = scope.count
      sum = scope.sum(:lot)
      return 0 if count.zero?

      (sum / count.to_f).round
    end

    def percent_enrollments_over_one_year(project_type_slug)
      numerator = enrollments_of_length(365.., project_type_slug)
      project_types = HudHelper.util.residential_project_type_numbers_by_code[project_type_slug]
      scope = enrollments.where(project_type: project_types)
      scope = scope.where(move_in_date: nil) if project_type_slug == :ph
      denominator = scope.count
      return 0 if denominator.zero?

      percent(denominator, numerator)
    end

    private def enrollments_of_length(range, project_type_slug)
      project_types = HudHelper.util.residential_project_type_numbers_by_code[project_type_slug]
      scope = enrollments.where(lot: range, project_type: project_types)
      scope = scope.where(move_in_date: nil) if project_type_slug == :ph
      scope.count
    end

    def goal_segments
      @goal_segments ||= goal_config&.active_segments
    end

    def completeness_target
      return nil unless goal_segments.present?

      # Return the bottom of the top segment
      goal_segments.values.map(&:first).max
    end

    def completeness(category)
      @completeness ||= {}
      @completeness[category] ||= begin
        completeness_data = results.group_by(&:category)[category]
        labels = completeness_data.map(&:title)
        columns = completeness_data.map(&:slug)
        data = {
          'Valid': completeness_data.map(&:percent_valid),
          'Invalid': completeness_data.map(&:percent_invalid),
        }
        data['Target'] = Array.new(columns.count) { completeness_target } if completeness_target.present?
        {
          labels: labels,
          data: data,
          columns: columns,
        }
      end
    end

    private def result_groups
      {
        'Clients' => {
          name_issues: Client,
          ssn_issues: Client,
          dob_issues: Client,
          race_issues: Client,
          sex_issues: Client,
          veteran_issues: Client,
          afghanistan_oef: Enrollment,
          iraq_oif: Enrollment,
          iraq_ond: Enrollment,
          military_branch: Enrollment,
          discharge_status: Enrollment,
          employed: Enrollment,
          employment_type_matches_status: Enrollment,
          not_employed_reason_matches_status: Enrollment,
        },
        'Enrollments' => {
          disabling_condition_issues: Enrollment,
          disability_at_entry_collected: Enrollment,
          living_situation_issues: Enrollment,
          hoh_validation_issues: Enrollment,
          no_hoh_issues: Enrollment,
          multiple_hoh_issues: Enrollment,
          hoh_client_location_issues: Enrollment,
          hp_targeting_criteria: Enrollment,
          vamc_station: Enrollment,
          no_veteran_in_household: Enrollment,
          hoh_not_veteran: Enrollment,
          date_to_street_issues: Enrollment,
          times_homeless_issues: Enrollment,
          months_homeless_issues: Enrollment,
          entry_date_entry_issues: Enrollment,
          exit_date_entry_issues: Enrollment,
          destination_issues: Enrollment,
          current_living_situation_issues: CurrentLivingSituation,
          unaccompanied_youth_issues: Enrollment,
          future_entry_date_issues: Enrollment,
          future_exit_date_issues: Enrollment,
          move_in_prior_to_start_issues: Enrollment,
          move_in_post_exit_issues: Enrollment,
          exit_date_issues: Enrollment,
          enrollment_outside_project_operating_dates_issues: Enrollment,
          dv_at_entry: Enrollment,
          annual_assessment_issues: Enrollment,
        },
        'Enrollment Length' => {
          lot_es_90_issues: Enrollment,
          lot_es_180_issues: Enrollment,
          lot_es_365_issues: Enrollment,
          days_since_last_service_so_90_issues: Enrollment,
          days_since_last_service_so_180_issues: Enrollment,
          days_since_last_service_so_365_issues: Enrollment,
          days_in_ph_prior_to_move_in_90_issues: Enrollment,
          days_in_ph_prior_to_move_in_180_issues: Enrollment,
          days_in_ph_prior_to_move_in_365_issues: Enrollment,
        },
        'Income and Benefits' => {
          income_from_any_source_at_entry: Enrollment,
          income_from_any_source_at_annual: Enrollment,
          income_from_any_source_at_exit: Enrollment,
          cash_income_as_expected_at_entry: Enrollment,
          cash_income_as_expected_at_annual: Enrollment,
          cash_income_as_expected_at_exit: Enrollment,
          ncb_as_expected_at_entry: Enrollment,
          ncb_as_expected_at_annual: Enrollment,
          ncb_as_expected_at_exit: Enrollment,
          hoh_income_percent_ami: Enrollment,
          total_monthly_income_at_entry: Enrollment,
          income_source_amounts_match_total_at_entry: Enrollment,
          total_monthly_income_at_exit: Enrollment,
          income_source_amounts_match_total_at_exit: Enrollment,
        },
        'Insurance' => {
          insurance_from_any_source_at_entry: Enrollment,
          insurance_from_any_source_at_annual: Enrollment,
          insurance_from_any_source_at_exit: Enrollment,
          insurance_as_expected_at_entry: Enrollment,
          insurance_as_expected_at_annual: Enrollment,
          insurance_as_expected_at_exit: Enrollment,
        },
        'Services' => {
          overlapping_entry_exit_issues: Client,
          overlapping_post_move_in_issues: Client,
          overlapping_nbn_issues: Client,
          overlapping_pre_move_in_issues: Client,
          days_since_last_service_es_90_issues: Enrollment,
          days_since_last_service_es_180_issues: Enrollment,
          days_since_last_service_es_365_issues: Enrollment,
          homeless_living_situation_issues: Enrollment,
          non_homeless_living_situation_issues: Enrollment,
        },
        'Inventory' => {
          dedicated_bed_issues: Inventory,
        },
      }
    end

    def uncache!
      update(result_cache: nil)
    end

    def result_cache_as_open_struct
      result_cache.map { |r| OpenStruct.new(r.deep_symbolize_keys) }
    end

    def results
      return result_cache_as_open_struct if result_cache.present?

      self.result_cache = [].tap do |r|
        result_groups.each do |category, slugs|
          slugs.each do |slug, item_class|
            stay_length_category, stay_length_limit = item_class.stay_length_limit(slug, self)
            # If we're looking at a result with a stay category option and we have a goal setup with stay lengths
            # only include those that match the goal, include all for a given category if no goal was set for that category
            next if stay_length_category.present? &&
              goal_config.stay_lengths.present? &&
              goal_config.stay_lengths.detect { |k, _| k == stay_length_category }.present? &&
              ! goal_config.stay_lengths.include?([stay_length_category, stay_length_limit])

            next if slug == :entry_date_entry_issues && goal_config.entry_date_entered_length == -1
            next if slug == :exit_date_entry_issues && goal_config.exit_date_entered_length == -1
            next if slug.in?([:date_to_street_issues, :times_homeless_issues, :months_homeless_issues]) &&
              ! goal_config.expose_ch_calculations
            next if slug == :annual_assessment_issues && ! goal_config.show_annual_assessments

            title = item_class.section_title(slug, self)
            denominator_cell = universe("#{title}__denominator")
            overall_count = denominator_cell.count
            numerator_cell = universe("#{title}__invalid")
            invalid_count = numerator_cell.count
            this_result = {
              title: title,
              description: item_class.section_description(slug, self),
              required_for: item_class.required_for(slug, self),
              category: category,
              invalid_count: invalid_count,
              total: overall_count,
              percent_invalid: percent(overall_count, invalid_count),
              percent_valid: percent(overall_count, overall_count - invalid_count),
              item_class: item_class.name,
              # detail_columns: item_class.detail_headers_for(slug, self),
              slug: slug,
              projects: {},
              project_types: {},
            }
            filter.effective_projects.each do |project|
              # Because some metrics don't include project_id, we need to
              # use client_id for those, currently those based off the Client class
              if item_class == Client
                overall_count = denominator_cell.
                  members.
                  where(item_class.arel_table[:destination_client_id].in(client_ids_for_project(project))).
                  count
                invalid_count = numerator_cell.
                  members.
                  where(item_class.arel_table[:destination_client_id].in(client_ids_for_project(project))).
                  count
              else
                overall_count = denominator_cell.
                  members.
                  where(item_class.arel_table[:project_id].eq(project.id)).
                  count
                invalid_count = numerator_cell.
                  members.
                  where(item_class.arel_table[:project_id].eq(project.id)).
                  count
              end
              next if overall_count.zero?

              this_result[:projects][project.id] = {
                invalid_count: invalid_count,
                total: overall_count,
              }
              this_result[:project_types][project.project_type_to_use] ||= { invalid_count: 0, total: 0 }
              this_result[:project_types][project.project_type_to_use][:invalid_count] += invalid_count
              this_result[:project_types][project.project_type_to_use][:total] += overall_count
            end
            r << this_result
          end
        end
      end
      save
      result_cache_as_open_struct
    end

    def categories
      @categories ||= ['Overall'] + result_groups.keys
    end

    def overall_client_count
      @overall_client_count ||= Client.client_scope(self).count
    end

    def overall_enrollment_count
      @overall_enrollment_count ||= report_scope.count
    end

    def overall_inventory_count
      @overall_inventory_count ||= Inventory.inventory_scope(self).count
    end

    def overall_current_living_situation_count
      @overall_current_living_situation_count ||= CurrentLivingSituation.current_living_situation_scope(self).count
    end

    def percent(total, partial)
      return 100 if total.blank? || total.zero?
      return 0 if partial.blank? || partial.zero?

      ((partial / total.to_f) * 100).round(1)
    end

    def category_percent_valid(results)
      denominator = results.map(&:total).sum
      return 100 if denominator.zero?

      numerator = results.map(&:invalid_count).sum
      category_percent_invalid = percent(denominator, numerator)
      (100 - category_percent_invalid).round(1)
    end

    private def client_ids_for_project(project)
      @client_ids_per_project ||= enrollments.pluck(:project_id, :destination_client_id).group_by(&:shift)
      @client_ids_per_project[project.id]&.flatten
    end

    private def count_category_setup
      {}.tap do |setup|
        categories.each do |cat|
          setup[cat] = { invalid_count: 0, total: 0 }
        end
      end
    end

    # { project_name: { overall: %, clients: %, enrollments: % ...}}
    def per_project_results
      @per_project_results ||= {}.tap do |r|
        results.each do |result|
          result.projects.each do |project_id, data|
            r[project_id] ||= count_category_setup.deep_dup
            r[project_id][result.category][:invalid_count] += data[:invalid_count]
            r[project_id][result.category][:total] += data[:total]
            r[project_id]['Overall'][:invalid_count] += data[:invalid_count]
            r[project_id]['Overall'][:total] += data[:total]
          end
        end
      end
    end

    # { project_type: { overall: %, clients: %, enrollments: % ...}}
    def per_project_type
      @per_project_type ||= {}.tap do |r|
        results.each do |result|
          result.project_types.each do |project_type_id, data|
            r[project_type_id] ||= count_category_setup.deep_dup
            r[project_type_id][result.category][:invalid_count] += data[:invalid_count]
            r[project_type_id][result.category][:total] += data[:total]
            r[project_type_id]['Overall'][:invalid_count] += data[:invalid_count]
            r[project_type_id]['Overall'][:total] += data[:total]
          end
        end
      end
    end
  end
end
