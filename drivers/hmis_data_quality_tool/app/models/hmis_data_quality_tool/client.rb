###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool
  class Client < ::HudReports::ReportClientBase
    self.table_name = 'hmis_dqt_clients'
    include ArelHelper
    include DqConcern
    acts_as_paranoid

    include HasPiiAttributes
    pii_attr :first_name
    pii_attr :last_name
    pii_attr :dob
    pii_attr :reporting_age, as: :age
    pii_attr :ssn

    attr_accessor :enrollments, :client_created_at

    REDACTED_PROJECT_NAME = '(Project Name Redacted)'
    REDACTED_IDENTIFIER = '(Redacted)'
    EMPTY_OVERLAP_LOOKUP = { project_names: {}, real_name_project_ids: Set.new, identifiers: {} }.freeze
    OVERLAP_DETAIL_COLUMNS = [
      :overlapping_entry_exit_details,
      :overlapping_nbn_details,
      :overlapping_pre_move_in_details,
      :overlapping_post_move_in_details,
    ].freeze
    OVERLAP_DETAIL_LABELS = {
      'group' => 'Overlap Pair',
      'entry_date' => 'Entry Date',
      'move_in_date' => 'Move-in Date',
      'exit_date' => 'Exit Date',
      'personal_id' => 'HMIS Personal ID',
      'hmis_enrollment_id' => 'HMIS Enrollment ID',
      'data_source' => 'Data Source',
      'project' => 'Project',
      'in_report' => 'Project Included in Report?',
      'id' => 'Warehouse Enrollment ID',
    }.freeze
    # Identifier columns are written as Excel text so leading zeros survive.
    OVERLAP_DETAIL_SPEC = StructuredData::ColumnSpec.new(
      labels: OVERLAP_DETAIL_LABELS,
      text_columns: ['id', 'personal_id', 'hmis_enrollment_id'],
      date_columns: ['entry_date', 'move_in_date', 'exit_date'],
    )

    has_many :hud_reports_universe_members, inverse_of: :universe_membership, class_name: 'HudReports::UniverseMember', foreign_key: :universe_membership_id
    belongs_to :client, class_name: 'GrdaWarehouse::Hud::Client', optional: true
    belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource', optional: true

    def project_id
      project_ids.first
    end

    # Why an SSN reported as "Full SSN reported" (1) fails the ssn_issues check; blank when it
    # passes. Any other SSN Data Quality fails on its own and the SSN Data Quality column says why.
    def ssn_issue_reason
      return unless ssn_data_quality == 1
      return 'SSN is blank.' if ssn.blank?

      HudHelper.util.invalid_social_reasons(ssn).join(' ')
    end

    def project_ids
      # Projects are preloaded in client_scope (source_enrollments: [:exit, :project]) which is used to build enrollments
      @project_ids ||= if enrollments.blank?
        []
      else
        enrollments.map { |en| en.project&.id }.compact.uniq
      end
    end

    def resolve_overlap_details(key, value, lookup)
      return value unless key.to_sym.in?(OVERLAP_DETAIL_COLUMNS)

      self.class.resolve_overlap_details(value, lookup || EMPTY_OVERLAP_LOOKUP)
    end

    def self.structured_value_spec(key)
      key.to_sym.in?(OVERLAP_DETAIL_COLUMNS) ? OVERLAP_DETAIL_SPEC : StructuredData::ColumnSpec::NONE
    end

    # Overlap detail entries across all overlap columns, with string keys
    def overlap_entries(columns: OVERLAP_DETAIL_COLUMNS)
      columns.flat_map do |column|
        Array.wrap(public_send(column)).flatten.map { |en| en.transform_keys(&:to_s) }
      end
    end

    def overlaps_outside_report?(columns)
      overlap_entries(columns: columns & OVERLAP_DETAIL_COLUMNS).any? { |en| en['outside_report'] }
    end

    # Swaps each project_id for the name the viewing user may see and adds the enrollment's identifiers.
    # Identifiers are redacted along with the project name, decided by the stored project_id, but stay
    # visible when the name is only masked as confidential. Redaction fails closed:
    # an entry outside the report with no project_id is redacted. Entries without a project_id that are
    # in the report were stored with a name and keep their identifiers.
    def self.resolve_overlap_details(details, lookup)
      Array.wrap(details).map do |pair|
        pair.map { |en| resolve_overlap_entry(en.transform_keys(&:to_s), lookup) }
      end
    end

    def self.resolve_overlap_entry(entry, lookup)
      project_id = entry.delete('project_id')
      outside = entry.delete('outside_report').present?
      entry['project'] = lookup[:project_names].fetch(project_id, REDACTED_PROJECT_NAME) if project_id
      entry['in_report'] = outside ? 'No' : 'Yes'

      identifiers_visible = project_id ? lookup[:real_name_project_ids].include?(project_id) : !outside
      identifiers = lookup[:identifiers].fetch(entry['id'], {})
      entry.merge(
        'personal_id' => identifiers_visible ? identifiers[:personal_id] : REDACTED_IDENTIFIER,
        'hmis_enrollment_id' => identifiers_visible ? identifiers[:hmis_enrollment_id] : REDACTED_IDENTIFIER,
        'data_source' => identifiers_visible ? identifiers[:data_source] : REDACTED_IDENTIFIER,
      )
    end

    def self.detail_headers
      {
        destination_client_id: { title: 'Warehouse Client ID' },
        first_name: { title: 'First Name' },
        last_name: { title: 'Last Name' },
        name_data_quality: { title: 'Name Data Quality', translator: ->(v) { "#{HudHelper.util.name_data_quality(v)} (#{v})" } },
        personal_id: { title: 'HMIS Personal ID' },
        dob: { title: 'DOB' },
        dob_data_quality: { title: 'DOB Data Quality', translator: ->(v) { "#{HudHelper.util.dob_data_quality(v)} (#{v})" } },
        am_ind_ak_native: { title: 'American Indian, Alaska Native, or Indigenous', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        asian: { title: 'Asian or Asian American', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        black_af_american: { title: 'Black, African American, or African', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        native_hi_pacific: { title: 'Native Hawaiian or Pacific Islander', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        white: { title: 'White', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        mid_east_n_african: { title: 'Middle Eastern or North African', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        hispanic_latinaeo: { title: 'Hispanic/Latina/e/o', translator: ->(v) { "#{HudHelper.util.no_yes(v&.to_i)} (#{v})" } },
        race_none: { title: 'Race None', translator: ->(v) { "#{HudHelper.util.race_none(v)} (#{v})" } },
        veteran_status: { title: 'Veteran Status', translator: ->(v) { "#{HudHelper.util.no_yes_reasons_for_missing_data(v)} (#{v})" } },
        sex: { title: 'Sex', translator: ->(v) { v.blank? ? '' : "#{HudHelper.util.sex(v)} (#{v})" } },
        ssn: { title: 'SSN', translator: ->(v) { masked_ssn(v) } },
        ssn_data_quality: { title: 'SSN Data Quality', translator: ->(v) { "#{HudHelper.util.ssn_data_quality(v)} (#{v})" } },
        ssn_issue_reason: { title: 'Invalid SSN Reason' },
        overlapping_entry_exit: { title: 'Overlapping Entry/Exit enrollments in ES, SH, and TH' },
        overlapping_entry_exit_details: { title: 'Overlapping Entry/Exit enrollments in ES, SH, and TH Details', sheet_title: 'Overlap Entry-Exit Details' },
        overlapping_nbn: { title: 'Overlapping Night-by-Night ES enrollments with other ES, SH, and TH' },
        overlapping_nbn_details: { title: 'Overlapping Night-by-Night ES enrollments with other ES, SH, and TH details', sheet_title: 'Overlap NbN Details' },
        overlapping_pre_move_in: { title: 'Overlapping Homeless Service After Move-in in PH' },
        overlapping_pre_move_in_details: { title: 'Overlapping Homeless Service After Move-in in PH details', sheet_title: 'Overlap Homeless After Move-in' },
        overlapping_post_move_in: { title: 'Overlapping Moved-in PH' },
        overlapping_post_move_in_details: { title: 'Overlapping Moved-in PH details', sheet_title: 'Overlap Moved-in PH Details' },
        ch_at_most_recent_entry: { title: 'Chronically Homeless at Most-Recent Entry' },
        ch_at_any_entry: { title: 'Chronically Homeless at Any Entry' },
      }.freeze
    end

    def self.masked_ssn(number)
      # pad with leading 0s if we don't have enough characters
      number = number.to_s.rjust(9, '0') if number.present?
      number.to_s.gsub(HudHelper.ssn_rgx, 'XXX-XX-\3')
    end

    def self.detail_headers_for_export
      return detail_headers if GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)

      # ssn_issue_reason describes the SSN's digits, so it is hidden wherever the SSN is
      detail_headers.except(:first_name, :last_name, :dob, :ssn, :ssn_issue_reason)
    end

    def self.detail_headers_for(slug, report, export:)
      header_source = if export
        detail_headers_for_export
      else
        detail_headers
      end
      headers = header_source.transform_values { |v| v.except(:translator) }
      section = sections(report)[slug.to_sym]
      columns = if section.present?
        section[:detail_columns]
      else
        # Handle CH details
        [
          :destination_client_id,
          :first_name,
          :last_name,
          :personal_id,
          :ch_at_most_recent_entry,
          :ch_at_any_entry,
        ]
      end
      return headers unless columns.present?

      headers.select { |k, _| k.in?(columns) }
    end

    # Because multiple of these calculations require inspecting all client enrollments
    # we're going to loop over the entire client scope once rather than
    # load it multiple times
    def self.calculate(report_items:, report:)
      destinations_counted = {}
      # Limit source clients to those with enrollments within the projects and range in the designated universe.
      # NOTE: this is a change for FY2024 where the LSA no longer includes multi-year DQ checks for clients
      client_ids_at_chosen_projects = GrdaWarehouse::Hud::Enrollment.joins(:project, :client).
        open_during_range(report.filter.range).
        merge(GrdaWarehouse::Hud::Project.where(id: report.filter.effective_project_ids)).
        pluck(c_t[:id]).to_set
      client_scope(report).find_in_batches do |batch|
        intermediate = {}
        batch.each do |client|
          client.source_clients.each do |sc|
            next unless client_ids_at_chosen_projects.include?(sc.id)

            item = report_item_fields_from_client(
              report_items: report_items,
              destination_client: client,
              source_client: sc,
              report: report,
            )
            sections(report).each do |_, calc|
              section_title = calc[:title]
              # Only count client's once in the overlapping sections so we don't balloon the counts
              destinations_counted[section_title] ||= Set.new
              next if calc[:count_once] && destinations_counted[section_title].include?(client.id)

              destinations_counted[section_title] << client.id if calc[:count_once]

              intermediate[section_title] ||= { denominator: {}, invalid: {} }
              intermediate[section_title][:denominator][sc] = item if calc[:denominator].call(item)
              intermediate[section_title][:invalid][sc] = item if calc[:limiter].call(item)
            end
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

    def self.client_scope(report)
      GrdaWarehouse::Hud::Client.joins(source_enrollments: [:service_history_enrollment, :project]).
        preload(:warehouse_client_source, :source_clients, source_enrollments: [:exit, :project]).
        merge(report.report_scope).distinct
    end

    def self.report_item_fields_from_client(report_items:, destination_client:, source_client:, report:)
      # we only need to do the calculations once, the values will be the same for any source client,
      # no matter how many times we see it
      report_item = report_items[source_client]
      return report_item if report_item.present?

      report_item = new(
        report_id: report.id,
        client_id: source_client.id,
        destination_client_id: destination_client.id, # to actually identify overlaps, we need to work against destination clients
      )
      report_item.first_name = source_client.FirstName
      report_item.last_name = source_client.LastName
      report_item.name_data_quality = source_client.NameDataQuality
      report_item.dob = source_client.DOB
      report_item.dob_data_quality = source_client.DOBDataQuality
      # Same fallback chain the APR uses, so the DOB validity checks match Q6a
      report_item.client_created_at = source_client.DateCreated || source_client.DateUpdated || DateTime.current
      # for simplicity, since we don't have a specific enrollment, calculate age as of the end of the reporting period
      report_item.reporting_age = source_client.age_on(report.filter.end)
      report_item.personal_id = source_client.PersonalID
      report_item.data_source_id = source_client.data_source_id
      report_item.am_ind_ak_native = source_client.AmIndAKNative
      report_item.asian = source_client.Asian
      report_item.black_af_american = source_client.BlackAfAmerican
      report_item.native_hi_pacific = source_client.NativeHIPacific
      report_item.white = source_client.White
      report_item.mid_east_n_african = source_client.MidEastNAfrican
      report_item.hispanic_latinaeo = source_client.HispanicLatinaeo
      report_item.race_none = source_client.RaceNone
      report_item.veteran_status = source_client.VeteranStatus
      report_item.sex = source_client.Sex
      report_item.ssn = source_client.SSN
      report_item.ssn_data_quality = source_client.SSNDataQuality
      # we need these for calculations, but don't want to store them permanently,
      # also, limit them to those that overlap the projects included and the date range of the report
      in_range_enrollments = destination_client.source_enrollments.select do |en|
        en.project.present? && en.open_during_range?(report.filter.range)
      end.uniq
      report_item.enrollments = in_range_enrollments.select { |en| en.project&.id&.in?(report.filter.effective_project_ids) }
      # Overlap checks may compare against the client's enrollments outside the report's projects;
      # everything else on the report item stays limited to the report's projects.
      overlap_enrollments = report.goal_config.global_overlap_checks ? in_range_enrollments : report_item.enrollments
      in_report_ids = report_item.enrollments.map(&:id).to_set
      overlaps = overlapping_entry_exit(enrollments: overlap_enrollments, report: report, in_report_ids: in_report_ids)
      report_item.overlapping_entry_exit = overlaps.count
      report_item.overlapping_entry_exit_details = overlaps.uniq
      overlaps, overlapping_nights = overlapping_nbn(enrollments: overlap_enrollments, report: report, in_report_ids: in_report_ids)
      report_item.overlapping_nbn = overlapping_nights.count
      report_item.overlapping_nbn_details = overlaps
      # NOTE: this is incorrectly named, this is homeless overlapping PH post move-in
      overlaps, overlapping_nights = overlapping_homeless_post_move_in(enrollments: overlap_enrollments, report: report, in_report_ids: in_report_ids)
      report_item.overlapping_pre_move_in = overlapping_nights.count
      report_item.overlapping_pre_move_in_details = overlaps
      overlaps = overlapping_post_move_in(enrollments: overlap_enrollments, report: report, in_report_ids: in_report_ids)
      report_item.overlapping_post_move_in = overlaps.count
      report_item.overlapping_post_move_in_details = overlaps.uniq
      report_item.ch_at_most_recent_entry = report_item.enrollments&.max_by(&:EntryDate)&.chronically_homeless_at_start?
      report_item.ch_at_any_entry = report_item.enrollments.map(&:chronically_homeless_at_start?)&.any?
      report_item
    end

    # check for overlapping ES entry exit, TH, SH
    def self.overlapping_entry_exit(enrollments:, report:, in_report_ids:)
      involved_enrollments = enrollments.select do |en|
        en.project&.es_entry_exit? || en.project&.sh? || en.project&.th?
      end

      return [] if involved_enrollments.blank? || involved_enrollments.count == 1

      ranges_overlap(enrollments: involved_enrollments, report: report, in_report_ids: in_report_ids)
    end

    # check for overlapping PH post-move-in
    def self.overlapping_post_move_in(enrollments:, report:, in_report_ids:)
      involved_enrollments = enrollments.select do |en|
        (en.project&.ph? && ! en.project&.rrh_sso_only?) ||
          (en.project&.other? && en.project.pay_for_success?)
      end

      return [] if involved_enrollments.blank? || involved_enrollments.count == 1

      ranges_overlap(enrollments: involved_enrollments, report: report, in_report_ids: in_report_ids, start_date_method: :MoveInDate)
    end

    # @return [Array] the overlapping pairs, and the distinct nights on which any of them overlap
    def self.overlapping_nbn(enrollments:, report:, in_report_ids:)
      involved_enrollments = enrollments.select do |en|
        en.project&.es? || en.project&.sh? || en.project&.th?
      end
      nbn_enrollments = involved_enrollments.select { |en| en.project.es_nbn? }
      return [[], []] if nbn_enrollments.blank? || involved_enrollments.one?

      nights_by_id = involved_enrollments.to_h { |en| [en.id, homeless_nights(en, report: report)] }
      overlaps = Set.new
      overlapping_nights = Set.new
      nbn_enrollments.each do |nbn_en|
        involved_enrollments.each do |en|
          next if nbn_en.id == en.id

          pair = overlap_pair(nbn_en, en, in_report_ids: in_report_ids)
          next unless pair

          nights = nights_by_id[nbn_en.id] & nights_by_id[en.id]
          next if nights.empty?

          overlaps << pair
          overlapping_nights.merge(nights)
        end
      end
      [overlaps, overlapping_nights]
    end

    # @return [Array] the overlapping pairs, and the distinct nights on which any of them overlap
    def self.overlapping_homeless_post_move_in(enrollments:, report:, in_report_ids:)
      homeless_enrollments = enrollments.select do |en|
        en.project&.es? || en.project&.sh? || en.project&.th?
      end
      return [[], []] if homeless_enrollments.blank?

      # moved-in PH enrollments and Pay for Success projects
      involved_enrollments = enrollments.select do |en|
        ((en.project&.ph? && ! en.project&.rrh_sso_only?) ||
         (en.project&.other? && en.project.pay_for_success?)) &&
          en.MoveInDate.present?
      end
      return [[], []] if involved_enrollments.blank?

      overlaps = Set.new
      overlapping_nights = Set.new
      homeless_enrollments.each do |h_en|
        pairs = involved_enrollments.filter_map do |en|
          pair = overlap_pair(h_en, en, in_report_ids: in_report_ids)
          [en, pair] if pair
        end
        next if pairs.empty?

        nights_homeless = homeless_nights(h_en, report: report)
        pairs.each do |en, pair|
          nights = nights_homeless & nights_stayed(en, from: en.MoveInDate, report: report)
          next if nights.empty?

          overlaps << pair
          overlapping_nights.merge(nights)
        end
      end
      [overlaps, overlapping_nights]
    end

    # Bed nights recorded within the enrollment for night-by-night shelters, otherwise every night of the stay.
    def self.homeless_nights(enrollment, report:)
      return nights_stayed(enrollment, from: enrollment.EntryDate, report: report) unless enrollment.project.bed_night_tracking?

      last_date = [enrollment.exit&.ExitDate, report.filter.end].compact.min
      enrollment.services.where(RecordType: 200, DateProvided: enrollment.EntryDate..last_date).pluck(:DateProvided)
    end

    # A client sleeps in the project on the start date but not on the exit date.
    def self.nights_stayed(enrollment, from:, report:)
      exit_date = enrollment.exit&.ExitDate
      last_night = [exit_date&.yesterday, report.filter.end].compact.min
      (from..last_night).to_a
    end

    # compare each enrollment to every other one and see if there are overlaps
    def self.ranges_overlap(enrollments:, report:, in_report_ids:, start_date_method: :EntryDate)
      overlaps = Set.new
      enrollments.product(enrollments).each do |batch|
        batch.each do |en|
          start_date = en.send(start_date_method)
          # We may be checking move-in dates and may not have one.
          next unless start_date.present?

          end_date = en.exit&.ExitDate || report.filter.end
          batch.each do |en2|
            next if en.id == en2.id

            start_date2 = en2.send(start_date_method)
            # We may be checking move-in dates and may not have one.
            next unless start_date2.present?

            end_date2 = en2.exit&.ExitDate || report.filter.end
            # three dots because starting on the end date is allowed, sorted by id so we can distinct later
            pair = overlap_pair(en, en2, in_report_ids: in_report_ids)
            overlaps << pair if pair && (start_date...end_date).overlaps?(start_date2...end_date2)
          end
        end
      end
      overlaps
    end

    # A pair is only reported when at least one enrollment is in the report's projects;
    # sorted by id so identical pairs found from either side dedupe.
    def self.overlap_pair(en_a, en_b, in_report_ids:)
      a_in_report = in_report_ids.include?(en_a.id)
      b_in_report = in_report_ids.include?(en_b.id)
      return unless a_in_report || b_in_report

      [
        simple_enrollment(en_a, in_report: a_in_report),
        simple_enrollment(en_b, in_report: b_in_report),
      ].sort_by { |m| m[:id] }
    end

    # Stores project_id rather than a name so the name can be resolved against the viewing user when displayed.
    def self.simple_enrollment(enrollment, in_report: true)
      simple = {
        id: enrollment.id,
        entry_date: enrollment.EntryDate,
        move_in_date: enrollment.MoveInDate,
        exit_date: enrollment.exit&.ExitDate,
        project_id: enrollment.project&.id,
      }
      return simple if in_report

      simple.merge(outside_report: true)
    end

    def self.sections(_)
      {
        race_issues: {
          title: 'Race',
          description: 'Race fields and Race None are incompatible, or invalid race response was recorded, or the responses are compatible, but Race None is "Data not collected" (99)',
          required_for: 'All',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :am_ind_ak_native,
            :asian,
            :black_af_american,
            :native_hi_pacific,
            :mid_east_n_african,
            :white,
            :hispanic_latinaeo,
            :race_none,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            # any fall outside accepted options
            values = [
              item.am_ind_ak_native,
              item.asian,
              item.black_af_american,
              item.native_hi_pacific,
              item.white,
              item.mid_east_n_african,
              item.hispanic_latinaeo,
            ]
            return true if (values - HudHelper.util.no_yes_options.keys).any?

            # any are yes and RaceNone is present and isn't "not collected"
            return true if values.include?(1) && item.race_none.present? && item.race_none != 99

            # all are no and RaceNone is not in 8, 9
            # note: RaceNone 99 will trigger an error even though all 0s and a 99 is a valid response
            # because race is required to be asked
            return true if values.all? { |m| m.in?([0]) } && ! item.race_none.in?([8, 9])

            false
          },
        },
        sex_issues: {
          title: 'Sex',
          description: 'Sex is blank, has an invalid value, or is "Data not collected" (99)',
          required_for: 'All',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            # Sex is blank
            return true if item.sex.blank?
            # Sex has an invalid value (not in valid set)
            return true unless HudHelper.util.sexes.key?(item.sex)
            # Sex is "Data not collected" (99) - flag as issue since field is required
            return true if item.sex == 99

            false
          },
        },
        dob_issues: {
          title: 'DOB',
          description: 'DOB is blank, DOB Data Quality is not "Full DOB reported" (1), DOB is before Jan. 1 1915, or DOB is after the client record was created, an enrollment record was created, or an entry date',
          required_for: 'All',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :dob,
            :dob_data_quality,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            # DOB is blank; the APR counts these regardless of DOB Data Quality
            return true if item.dob.blank?
            # Any response other than "Full DOB reported" is an error when a DOB is present.
            # The APR normalizes 8, 9 and any unexpected value to 99 before counting Q6a.
            return true unless item.dob_data_quality == 1
            # before 1/1/1915
            return true if item.dob < '1915-01-01'.to_date
            # recorded before the client or the enrollment existed
            return true if item.dob > item.client_created_at
            return true if item.enrollments.any? { |en| en.DateCreated.present? && item.dob > en.DateCreated }
            # after any entry date
            return true if item.enrollments.any? { |en| en.EntryDate < item.dob }

            false
          },
        },
        ssn_issues: {
          title: 'Social Security Number',
          description: 'SSN is blank, SSN Data Quality is not "Full SSN reported" (1), or the SSN breaks a HUD validity rule',
          required_for: 'All',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :ssn,
            :ssn_data_quality,
            :ssn_issue_reason,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            # Any response other than "Full SSN reported" is an error, including when the SSN is
            # blank; the APR counts blank SSNs regardless of SSN Data Quality
            return true unless item.ssn_data_quality == 1

            # Full SSN reported, but the SSN is blank or the value isn't one
            item.ssn_issue_reason.present?
          },
        },
        name_issues: {
          title: 'Name',
          description: 'First or last name is blank, or Name Data Quality is not "Full name reported" (1)',
          required_for: 'All',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :name_data_quality,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            # A missing name is an error regardless of Name Data Quality
            return true if item.first_name.blank? || item.last_name.blank?
            # Any response other than "Full name reported" is an error
            return true unless item.name_data_quality == 1

            false
          },
        },
        veteran_issues: {
          title: 'Veteran Status',
          description: 'Veteran Status is "Data not collected" (99) or blank for adults',
          required_for: 'Adults (as of report end)',
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :veteran_status,
          ],
          denominator: ->(item) { item.reporting_age.present? && item.reporting_age >= 18 },
          limiter: ->(item) {
            return false if item.reporting_age.blank? || item.reporting_age < 18
            return true if item.veteran_status == 99 || item.veteran_status.blank?

            false
          },
        },
        overlapping_entry_exit_issues: {
          title: 'Overlapping Entry/Exit enrollments in ES, SH, and TH',
          description: 'Homeless projects using Entry/Exit tracking methods should not have overlapping enrollments.',
          required_for: 'All',
          count_once: true,
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :overlapping_entry_exit,
            :overlapping_entry_exit_details,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            item.overlapping_entry_exit.positive?
          },
        },
        overlapping_nbn_issues: {
          title: 'Overlapping Night-by-Night ES enrollments with other ES, SH, and TH',
          description: 'Clients with any ES NbN bed night on the same date as a stay in another ES, SH, or TH enrollment are included.',
          required_for: 'All',
          count_once: true,
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :overlapping_nbn,
            :overlapping_nbn_details,
          ],
          denominator: ->(_item) { true },
          limiter: ->(item) {
            item.overlapping_nbn.positive?
          },
        },
        # NOTE: this is incorrectly named, this is homeless overlapping PH post move-in
        overlapping_pre_move_in_issues: {
          title: 'Overlapping Homeless Service After Move-in in PH',
          description: 'Bed nights in ES, SH or TH must not overlap with days housed in RRH, PSH or OPH. Clients with any overlapping homeless night are included.',
          required_for: 'Adults',
          count_once: true,
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :overlapping_pre_move_in,
            :overlapping_pre_move_in_details,
          ],
          denominator: ->(item) { item.reporting_age.present? && item.reporting_age >= 18 },
          limiter: ->(item) {
            return false unless item.reporting_age.present? && item.reporting_age >= 18

            item.overlapping_pre_move_in.positive?
          },
        },
        overlapping_post_move_in_issues: {
          title: 'Overlapping Moved-in PH',
          description: 'Client\'s should not be housed in more than one project at a time.',
          required_for: 'Adults',
          count_once: true,
          detail_columns: [
            :destination_client_id,
            :personal_id,
            :first_name,
            :last_name,
            :reporting_age,
            :sex,
            :overlapping_post_move_in,
            :overlapping_post_move_in_details,
          ],
          denominator: ->(item) { item.reporting_age.present? && item.reporting_age >= 18 },
          limiter: ->(item) {
            return false unless item.reporting_age.present? && item.reporting_age >= 18

            item.overlapping_post_move_in.positive?
          },
        },
      }
    end
  end
end
