###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# A HUD Report instance
# @see docs/features/warehouse/hud-report-framework.md
#
# While the model supports STI, this is not commonly used to identify report type. Instead, the report_name is used to
# indicate the type of report. For example:
#  - "Annual PATH Report - FY 2024",
#  - "HMIS Data Quality Report - FY 2024",
#  - "System Performance Measures - FY 2024"
module HudReports
  class ReportInstance < GrdaWarehouseBase
    acts_as_paranoid
    include ActionView::Helpers::DateHelper
    include SafeInspectable
    # Extensions from drivers — see docs/architecture/08-concepts/08-3-driver-module-pattern.md
    include HopwaCaper::HudReports::ReportInstanceExtension
    include HudSpmReport::HudReports::ReportInstanceExtension
    include HudReportArchival

    self.table_name = 'hud_report_instances'

    # Reference to the ActiveJob instance currently processing this report
    attr_accessor :active_job

    belongs_to :user, optional: true
    # Set when another report ran this one as part of its own run.
    belongs_to :parent_report, polymorphic: true, optional: true
    has_many :report_cells # , dependent: :destroy # for the moment, this is too slow
    has_many :universe_cells, -> do
      universe
    end, class_name: 'ReportCell'
    has_many :household_contexts, class_name: 'HudReports::HouseholdContext', foreign_key: 'report_instance_id', dependent: :delete_all
    has_many :checkpoints, class_name: 'HudReports::ReportCheckpoint', foreign_key: 'hud_report_instance_id', dependent: :destroy
    scope :manual, -> { where(manual: true) }
    scope :automated, -> { where(manual: false) }
    scope :complete, -> { where.not(completed_at: nil) }
    scope :incomplete, -> { where(completed_at: nil) }
    scope :started, -> { where(state: 'Started') }
    scope :created_recently, -> { where(created_at: 24.hours.ago .. Time.current) }
    scope :diet, -> { select(column_names - ['options', 'project_ids', 'build_for_questions', 'question_names']) }
    scope :for_report, ->(report_name) { where(report_name: report_name) }
    scope :viewable_by, ->(user) { user.can_view_all_hud_reports? ? all : where(user_id: user.id) }

    def snapshot_completed?
      snapshot_status == HudReports::GeneratorBase::COMPLETED
    end

    def mark_snapshot_started!
      update!(snapshot_status: HudReports::GeneratorBase::STARTED)
    end

    def mark_snapshot_completed!
      update!(snapshot_status: HudReports::GeneratorBase::COMPLETED)
    end

    # A link back to the report that ran this one, for the viewer, or nil when there isn't one they can open.
    # @return [Hash, nil] { label:, path: }
    def parent_report_link(user, table: nil, cell: nil)
      return unless parent_report.respond_to?(:sub_report_link)

      parent_report.sub_report_link(self, user: user, table: table, cell: cell)
    end

    def policy_class
      GrdaWarehouse::AuthPolicies::HudReportPolicy
    end

    # Built once from both registries; a spec that stubs or changes either registry must call
    # reset_report_definition_urls! afterwards.
    def self.report_definition_url_for(report_name)
      report_definition_urls[report_name]
    end

    def self.reset_report_definition_urls!
      HudReports::ReportInstance.instance_variable_set(:@report_definition_urls, nil)
    end

    def self.report_definition_urls
      HudReports::ReportInstance.instance_variable_get(:@report_definition_urls) ||
        HudReports::ReportInstance.instance_variable_set(:@report_definition_urls, build_report_definition_urls)
    end

    def self.build_report_definition_urls
      config = Rails.application.config
      config.hud_reports.merge(config.hud_report_definition_aliases).to_h do |class_name, options|
        [class_name.constantize.title, HudReports::GeneratorBase.definition_url_for_helper(options.fetch(:helper))]
      end
    end
    private_class_method :report_definition_urls, :build_report_definition_urls

    def report_definition_url
      HudReports::ReportInstance.report_definition_url_for(report_name)
    end

    # Pass parent_report when another report runs this one; see HudReports::SubReportParent.
    def self.from_filter(filter, report_name, build_for_questions:, parent_report: nil)
      new(
        parent_report: parent_report,
        report_name: report_name,
        build_for_questions: build_for_questions,
        remaining_questions: build_for_questions,
        user_id: filter.user_id,
        project_ids: filter.effective_project_ids,
        start_date: filter.start&.to_date,
        end_date: filter.end&.to_date,
        coc_codes: filter.coc_codes,
        options: filter.to_h,
      )
    end

    def current_status(include_error_details: true)
      # Same label as Reporting::Status (SimpleReports warehouse history): once DB rows are purged,
      # list views show Archived instead of Completed.
      return 'Archived' if purged?

      # Sometimes the report attempts to run again and ends up in the Started state, short circuit if we know this
      # isn't going to run successfully
      if error_details.present?
        return "Failed: #{error_details}" if include_error_details

        return 'Failed'
      end

      case state
      when 'Waiting'
        if job_failed? || related_job.blank?
          # provide a "fast fail" if the delayed job failed or we can't find one
          'Failed'
        else
          'Queued to start'
        end
      when 'Started'
        if started_at.present? && started_at < 24.hours.ago
          'Failed'
        elsif job_failed?
          # provide a "fast fail" if the delayed job failed (and we can find one)
          'Failed'
        elsif related_job.blank?
          # if the related delayed job has been deleted, probably because it failed and was cleaned up
          'Failed'
        elsif started_at.present?
          "#{state} at #{started_at}"
        else
          state
        end
      when 'Completed'
        if started_at.present? && completed_at.present?
          "#{state} in #{total_duration_in_words} <br/> #{completed_at} ".html_safe
        else
          state
        end
      when 'Failed'
        if error_details.present? && include_error_details
          "#{state}: #{error_details}"
        else
          state
        end
      else
        'Failed'
      end
    end

    def failures
      report_cells.where.not(error_messages: nil).pluck(:question, :cell_name, :status, :error_messages)
    end

    def reset_question(question)
      cells = report_cells.where(question: question)
      # NOTE: This method handles the generic cleanup of report cells and universe members.
      # For question-specific cleanup of derived records (e.g., SPM's Return records),
      # implement the QuestionBase::reset_derived_data hook, which is called automatically
      # before this method during a retry.
      HudReports::UniverseMember.where(report_cell_id: cells.select(:id)).delete_all
      cells.delete_all
    end

    def total_duration_in_words
      # only report out if the job is completed
      return unless started_at && completed_at

      # if this report was created before we used checkpoints, calculate from completed_at
      checkpoint_seconds = checkpoints.calculate_duration_seconds
      return distance_of_time_in_words(started_at, completed_at) if checkpoint_seconds.nil?

      distance_of_time_in_words(0, checkpoint_seconds)
    end

    private def job_failed?
      related_job.present? && related_job.failed?
    end

    def related_job
      # See if we can find a related job (this is really overloading the jobs_for_class scope, but should work)
      dj = Delayed::Job.jobs_for_class('RunReportJob').jobs_for_class(id.to_s)
      # If we didn't find an obvious match, just return nothing
      dj&.first unless dj.many?
    end

    # Mark a question as started
    #
    # @param question [String] the question name (e.g., 'Q1')
    # @param tables [Array<String>] the names of the tables in a question
    # FIXME: maybe a single question column on report_instance to track if this is a single
    # question run or all questions.... Need better start/complete logic
    def start(question, tables)
      universe(question).update!(status: 'Started', metadata: { tables: Array(tables) })
    end

    def start_report
      # Only set started_at on the very first run
      self.started_at ||= Time.current

      update!(state: 'Started', started_at: started_at)
    end

    def check_halt_status!
      active_job&.check_halt_status!
    end

    def track_progress(checkpoint_name)
      raise unless checkpoint_name.present?

      check_halt_status!

      # If this step has already been successfully completed, skip it (resume)
      existing = checkpoints.find_by(name: checkpoint_name, status: 'success')
      return existing if existing

      checkpoint = checkpoints.create!(name: checkpoint_name, started_at: Time.current, status: 'running')
      status = 'success'

      begin
        yield
      rescue StandardError
        status = 'error'
        raise
      ensure
        checkpoint.update!(completed_at: Time.current, status: status)
      end

      checkpoint
    end

    # Mark a question as completed
    #
    # @param question [String] the question name (e.g., 'Question 1')
    def complete(question)
      universe(question).update!(status: 'Completed')
      @preload_answers&.delete(question) # Clear memoized cells for this question
      complete_report if remaining_questions.empty?
    end

    def complete_report
      return if @failed

      update!(state: 'Completed', completed_at: Time.current)
    end

    def completed_questions
      report_cells.where(status: 'Completed').pluck(:question)
    end

    def completed?
      state == 'Completed'
    end

    def failed?
      current_status == 'Failed'
    end

    def running?
      return false if started_at.present? && started_at < 24.hours.ago
      return false if started_at.blank? && created_at < 24.hours.ago
      return false if failed?

      state.in?(['Waiting', 'Started'])
    end

    # Can be used to preload all answers for a question
    # Example: @report.preload_answers('Question 1').answer(question: 'Question 1', cell: 'B4')
    def preload_answers(question)
      @preload_answers ||= {}
      @preload_answers[question] ||= report_cells.where(question: question, universe: false).index_by(&:cell_name)
      self # return self to allow for chaining
    end

    # An answer cell in a question
    #
    # @param question [String] the question name (e.g., 'Q1')
    # @param cell [String] the cell name (e.g, 'B2')
    # @return [ReportCell] the answer cell
    def answer(question:, cell: nil)
      preloaded_answer = @preload_answers.try(:[], question).try(:[], cell)
      return preloaded_answer if preloaded_answer.present?

      report_cells.
        where(question: question, cell_name: cell, universe: false).
        first_or_create
    end

    # The universe of members (such as clients) for a question
    #
    # The per-question universe allows us to explain why a given member was not included in a cell; the inverse of
    # explaining why member was included in a cell using the cell members. As of this writing this universe is not
    # exposed in the UI
    #
    # @param question [String] the question name (e.g., 'Q1')
    # @return [ReportCell] the universe cell
    def universe(question)
      universe_scope(question).first_or_create
    end

    # DANGER. This deletes the reports data without changing its state.
    # Usefully for debugging, it should be be considered private and
    # perhaps integrated with start_report, complete_report, start(question), complete(question)
    def _purge_universe
      # clear the polymorphic graph of universe membership
      universe_members = HudReports::UniverseMember.with_deleted.
        where(report_cell_id: report_cells)

      # universe_membership_type
      universe_members.distinct.pluck(
        :universe_membership_type,
        :universe_membership_id,
      ).group_by(&:first).each do |sti_type, joins|
        klass = sti_type.constantize
        ids = joins.map(&:second)
        # purge (really delete the data)
        klass.with_deleted.where(id: ids).delete_all
      end

      # now we can kill the universe_members
      universe_members.delete_all

      # and now the cells
      report_cells.with_deleted.delete_all
    end

    def existing_universe(question)
      report_cells.find_by(question: question, universe: true)
    end

    private def universe_scope(question)
      report_cells.where(question: question, universe: true)
    end

    def included_questions
      universe_cells.map(&:question)
    end

    def generated_uploadable_version?
      question_names.include?('HDX Upload')
    end

    # TODO: replace with equivalent method on drilldownContext
    # only allow alpha numeric
    def valid_cell_name(cell_name)
      cell_name&.match(/[A-Z0-9]+/i).to_s
    end

    # TODO: replace with equivalent method on drilldownContext
    # only allow alpha numeric, and dashes
    def valid_table_name(table)
      table&.match(/[A-Z0-9-]+/i).to_s
    end

    def as_markdown
      io = StringIO.new
      question_names.each do |question|
        metadata = existing_universe(question)&.metadata
        next unless metadata

        io << "## #{question}\n"
        Array(metadata['tables']).compact.each do |table|
          io.puts "### Table: #{table}\n"

          exporter = HudReports::CsvExporter.new(self, table)
          columns = exporter.display_column_names.to_a
          rows = exporter.as_array.map { |row| row.map { |c| c.to_s.gsub(/\n/, '') } }

          io.puts "#{ANSI::Table.new [columns] + rows[1..]}\n"
        end
      end

      io.string
    end

    # convenience method
    def report_range
      start_date..end_date
    end
  end
end
