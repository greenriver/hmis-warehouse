# frozen_string_literal: true

###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# One time migration of in-progress AZ Intake answers to new link IDs. See OneTimeAzPlsWipLinkIds20261210.
#
# Run immediately after the AZ deploy that moves these questions into Prior Living Situation (#9981).
#
# Usage:
#   rails driver:hmis:one_time_az_pls_wip_link_ids_20261210          # dry run (default)
#   rails driver:hmis:one_time_az_pls_wip_link_ids_20261210[true]    # dry run
#   rails driver:hmis:one_time_az_pls_wip_link_ids_20261210[false]   # apply
desc 'One time copy of in-progress AZ Intake answers to the 3.917A link IDs (dry_run defaults to true)'
task :one_time_az_pls_wip_link_ids_20261210, [:dry_run] => [:environment] do |_task, args|
  dry_run = args[:dry_run].nil? || args[:dry_run].to_s == 'true'
  raise 'dry_run must be true or false' unless args[:dry_run].nil? || args[:dry_run].to_s.in?(['true', 'false'])

  OneTimeAzPlsWipLinkIds20261210.new(dry_run: dry_run).run!
end

# #9981 moved three AZ custom questions from Project Entry into both versions of Prior Living
# Situation on the Intake. The 3.917B copies kept the original link IDs; the 3.917A copies
# (ES, SO and SH projects) use an `_a` suffix. In-progress assessments store their answers
# only in FormProcessor#values, keyed by link ID, and the frontend fills the form from those
# keys, so in-progress ES, SO and SH Intakes would reopen with these answers blank.
#
# For every in-progress Intake, copies each answer from the original link ID to the `_a` link
# ID. The original key is kept, because the 3.917B copies still use it. An extra `_a` key on a
# 3.917B form is ignored by the frontend, so project type isn't checked. Assessments that
# already have the `_a` key are left alone, so re-running is a no-op.
#
# Saved with save!, so PaperTrail records a version for each changed form processor.
#
# Usage from a console (after `Rails.application.load_tasks`):
#   OneTimeAzPlsWipLinkIds20261210.new(dry_run: true).run!
class OneTimeAzPlsWipLinkIds20261210
  LINK_IDS = ['primaryreasonforhomle', 'locationofpriorreside', 'hud_zipcodelastpermaddr'].freeze

  Summary = Data.define(:candidates, :updated_assessment_ids, :dry_run)

  def initialize(dry_run: true)
    @dry_run = dry_run
  end

  def run!
    candidates = 0
    updated_ids = []

    Hmis::Form::FormProcessor.transaction do
      Hmis::Hud::CustomAssessment.in_progress.intakes.preload(:form_processor).find_each do |assessment|
        processor = assessment.form_processor
        next unless processor&.values.present?

        candidates += 1
        values = copy_values(processor.values)
        next if values == processor.values

        updated_ids << assessment.id
        next if @dry_run

        processor.values = values
        processor.save!
      end
    end

    summary = Summary.new(candidates: candidates, updated_assessment_ids: updated_ids, dry_run: @dry_run)
    report(summary)
    summary
  end

  private

  def copy_values(values)
    LINK_IDS.each_with_object(values.dup) do |link_id, result|
      new_link_id = "#{link_id}_a"
      next unless result.key?(link_id)
      next if result.key?(new_link_id)

      result[new_link_id] = result[link_id]
    end
  end

  def report(summary)
    prefix = @dry_run ? '[DRY RUN] ' : ''
    verb = @dry_run ? 'would update' : 'updated'
    puts "#{prefix}#{summary.candidates} in-progress Intakes with saved values, #{verb} #{summary.updated_assessment_ids.size}"
    puts "#{prefix}Assessment IDs: #{summary.updated_assessment_ids.join(', ')}" if summary.updated_assessment_ids.any?
  end
end
