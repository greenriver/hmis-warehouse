###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::MigrateAssessmentsJob, type: :model do
  # Every related record the assessment's FormProcessor references, in any HUD column.
  def attached_records(assessment)
    [
      :health_and_dv,
      :income_benefit,
      :physical_disability,
      :developmental_disability,
      :chronic_health_condition,
      :hiv_aids,
      :mental_health_disorder,
      :substance_use_disorder,
      :exit,
      :youth_education_status,
      :employment_education,
      :current_living_situation,
    ].map { |rec| assessment.send(rec) }.uniq.compact
  end

  # Assessments the job's cached HUD users hold in memory via the `assessments` inverse (not a DB query).
  def assessments_held_by_cached_users(job)
    users = job.instance_variable_get(:@hud_users_by_id)&.values.to_a + [job.instance_variable_get(:@system_user)].compact
    expect(users).not_to be_empty # guards against a renamed cache making the leak specs pass vacuously
    users.flat_map { |u| u.association(:assessments).target }
  end

  # A non-WIP enrollment with no intake in a second HMIS data source. Assessments built from related
  # records are validated against the job's data source, but synthetic intakes are imported without
  # validation, so `generate_empty_intakes: true` would create one for this enrollment if the job's
  # data-source scoping were lost.
  def create_enrollment_in_other_data_source
    ds2 = create(:hmis_data_source)
    u2 = create(:hmis_hud_user, data_source: ds2)
    o2 = create(:hmis_hud_organization, data_source: ds2, user: u2)
    p2 = create(:hmis_hud_project, data_source: ds2, organization: o2, user: u2)
    c2 = create(:hmis_hud_client, data_source: ds2, user: u2)
    create(:hmis_hud_enrollment, data_source: ds2, project: p2, client: c2)
  end

  context 'builds simple assesssment' do
    let!(:ds1) { create(:hmis_data_source) }
    let!(:u1) { create :hmis_hud_user, data_source: ds1 }
    let!(:o1) { create :hmis_hud_organization, data_source: ds1, user: u1 }
    let!(:p1) { create :hmis_hud_project, data_source: ds1, organization: o1, user: u1 }
    let!(:c1) { create :hmis_hud_client, data_source: ds1, user: u1 }
    let!(:e1) { create :hmis_hud_enrollment, data_source: ds1, project: p1, client: c1 }

    # Full record set for Entry and Annual
    let!(:records_by_data_collaction_stage) do
      result = {}
      [
        [1, 1.month.ago], # Entry
        [2, 1.week.ago], # Update
        [3, 1.day.ago], # Exit
      ].each do |dcs, date|
        records = []
        shared_attributes = {
          data_source: ds1,
          enrollment: e1,
          client: c1,
          data_collection_stage: dcs,
          information_date: date,
          date_created: date,
          date_updated: date,
        }
        # If this is entry or exit, offset the date for one record to ensure that it still gets grouped into one assessment
        records << create(:hmis_income_benefit, **shared_attributes, information_date: [1, 3].include?(dcs) ? date - 2.days : date)
        # Offset some of the date_created values to ensure earliest is chosen
        records << create(:hmis_health_and_dv, **shared_attributes, date_created: date - 1.day)
        records << create(:hmis_youth_education_status, **shared_attributes, date_created: date - 2.days)
        # Offset some of the date_updated values to ensure latest is chosen
        records << create(:hmis_employment_education, **shared_attributes, date_updated: date - 7.days)

        # create 1 record per disability type
        HudHelper.util.disability_types.keys.each do |typ|
          records << create(:hmis_disability, disability_type: typ, **shared_attributes)
        end

        if dcs == 3
          records << create(
            :hmis_hud_exit,
            exit_date: date,
            **shared_attributes.except(:data_collection_stage, :information_date),
          )
        end
        result[dcs] = records
      end
      result
    end

    describe 'happy path' do
      it 'creates new assessments correctly when all records are available' do
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)

        expect(e1.custom_assessments.count).to eq(3)
        expect(e1.custom_assessments.map(&:data_collection_stage).sort).to eq([1, 2, 3])
        [1, 2, 3].each do |dcs|
          assessment = e1.custom_assessments.where(data_collection_stage: dcs).first!
          expected_records = records_by_data_collaction_stage[dcs]
          # Assessment Date should be MIN from records' information dates, except...
          information_date = expected_records.pluck(:information_date).compact.min
          exit_date = expected_records.pluck(:exit_date).compact.max
          expected_assmt_date = exit_date || information_date # ...if exit_date is provided, it's prioritized even if it isn't the minimum
          expect(assessment.assessment_date).to eq(expected_assmt_date)
          # User should be the most recent updated
          expect(assessment.user).to eq(expected_records.max_by(&:date_updated).user)
          # Date created should be MIN from records
          expect(assessment.date_created.to_fs(:db)).to eq(expected_records.map(&:date_created).min.to_fs(:db))
          # Date updated should be MAX from records
          expect(assessment.date_updated.to_fs(:db)).to eq(expected_records.map(&:date_updated).max.to_fs(:db))

          expect(attached_records(assessment)).to contain_exactly(*expected_records), "Data collection stage #{dcs}"
        end
      end

      it 'ignores enrollment_ids that belong to another data source' do
        other_enrollment = create_enrollment_in_other_data_source

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, enrollment_ids: [e1.id, other_enrollment.id], generate_empty_intakes: true)

        expect(e1.custom_assessments.intakes.count).to eq(1)
        expect(Hmis::Hud::CustomAssessment.where(enrollment_id: other_enrollment.enrollment_id)).to be_empty
      end

      it 'ignores project_ids that belong to another data source' do
        other_enrollment = create_enrollment_in_other_data_source

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, project_ids: [other_enrollment.project.id], generate_empty_intakes: true)

        expect(Hmis::Hud::CustomAssessment.count).to eq(0)
      end

      it 'creates assessments only in specified projects' do
        p2 = create(:hmis_hud_project, data_source: ds1, organization: o1)
        e2 = create(:hmis_hud_enrollment, data_source: ds1, project: p2, client: c1)
        create(:hmis_income_benefit, data_source: ds1, enrollment: e2, client: c1, data_collection_stage: 1)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, project_ids: [p2.id])

        expect(e1.custom_assessments).to be_empty # didn't create assessment for p1 enrollment
        expect(e2.intake_assessment).to be_present
      end

      it 'creates assessments only in specified enrollment scope' do
        e2 = create(:hmis_hud_enrollment, data_source: ds1, client: c1)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, enrollment_ids: [e2.id], generate_empty_intakes: true)

        expect(e1.custom_assessments).to be_empty # didn't create assessment for p1 enrollment
        expect(e2.intake_assessment).to be_present
      end

      it 'creates assessments only in specified projects (no assessments to create)' do
        p2 = create(:hmis_hud_project, data_source: ds1, organization: o1)
        num = Hmis::Hud::CustomAssessment.all.size
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, project_ids: [p2.id])
        expect(Hmis::Hud::CustomAssessment.all.size).to eq(num)
      end

      it 'does nothing if assessment exists' do
        entry_assessment = create(:hmis_custom_assessment, data_collection_stage: 1, assessment_date: 1.month.ago, enrollment: e1, data_source: ds1, client: c1)
        old_form_processor = entry_assessment.form_processor
        expect(e1.custom_assessments.intakes.size).to eq(1)
        expect(e1.intake_assessment.form_processor).to eq(old_form_processor)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)

        expect(e1.custom_assessments.intakes.size).to eq(1)
        expect(e1.intake_assessment).to eq(entry_assessment)
        expect(e1.intake_assessment.form_processor).to eq(old_form_processor)
      end

      it 'does not keep built assessments in memory on the cached HUD users' do
        job = described_class.new
        job.perform(data_source_id: ds1.id)

        expect(e1.custom_assessments.count).to eq(3)
        expect(assessments_held_by_cached_users(job)).to be_empty
      end

      it 'falls back to the system user when the related records have an unknown UserID' do
        records_by_data_collaction_stage[1].each { |r| r.update_columns(UserID: 'a-non-existent-user-id') }

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)

        system_user_id = Hmis::Hud::User.system_user(data_source_id: ds1.id).user_id
        expect(e1.custom_assessments.intakes.sole.user_id).to eq(system_user_id)
      end

      it 'ignores records tied to wip enrollments' do
        e1.save_in_progress
        expect do
          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)
        end.to change(e1.custom_assessments, :count).by(0)
      end

      describe 'atomicity' do
        it 'creates no assessments when the FormProcessor import fails' do
          # recursive import inserts FormProcessors via bulk_import, a separate statement from the
          # CustomAssessment insert. Failing it here simulates a DB error between the two statements.
          allow(Hmis::Form::FormProcessor).to receive(:bulk_import).and_raise(ActiveRecord::StatementInvalid, 'simulated failure')

          expect do
            Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)
          end.to raise_error(ActiveRecord::StatementInvalid, /simulated failure/)

          expect(e1.custom_assessments).to be_empty
          expect(Hmis::Form::FormProcessor.joins(:custom_assessment).where(custom_assessment: { enrollment_id: e1.enrollment_id })).to be_empty
        end
      end

      describe 'upsert' do
        let!(:intake_assessment) { create(:hmis_custom_assessment, data_collection_stage: 1, assessment_date: 1.month.ago, enrollment: e1, data_source: ds1, client: c1) }
        let!(:fully_custom_assessment) { create(:hmis_custom_assessment, data_collection_stage: 99, assessment_date: 2.days.ago, enrollment: e1, data_source: ds1, client: c1) }
        let(:entry_records) { records_by_data_collaction_stage[1] }

        it 'reconciles existing HUD assessments in place, preserving ids and leaving fully-custom assessments untouched' do
          assessment_id = intake_assessment.id
          form_processor_id = intake_assessment.form_processor.id
          custom_form_processor_id = fully_custom_assessment.form_processor.id

          # Before upsert the existing intake has no HUD references attached
          expect(intake_assessment.form_processor.income_benefit).to be_nil
          expect(intake_assessment.form_processor.health_and_dv).to be_nil

          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)

          # No duplicate intake was created, and the record ids are preserved
          expect(e1.custom_assessments.where(data_collection_stage: 1).count).to eq(1)
          expect(e1.custom_assessments.intakes.sole.id).to eq(assessment_id) # unchanged
          intake_assessment.reload
          expect(intake_assessment.form_processor.id).to eq(form_processor_id) # unchanged

          # Every Entry-stage record is attached to the existing FormProcessor, including the disability fan-out columns
          expect(attached_records(intake_assessment)).to contain_exactly(*entry_records)

          # Metadata is recomputed from the related records (was 2019-01-01 from the factory)
          expect(intake_assessment.date_created.to_fs(:db)).to eq(entry_records.map(&:date_created).min.to_fs(:db))
          expect(intake_assessment.user).to eq(entry_records.max_by(&:date_updated).user)

          # Fully-custom (stage 99) assessment is untouched
          expect(fully_custom_assessment.reload.id).to eq(fully_custom_assessment.id)
          expect(fully_custom_assessment.data_collection_stage).to eq(99)
          expect(fully_custom_assessment.form_processor.id).to eq(custom_form_processor_id)
        end

        it 'clears migrate-owned references that no longer have a matching record' do
          # Point the existing FormProcessor at an employment_education record that is not part of the
          # current entry data, then remove the current entry employment_education so there's nothing to
          # reconcile it to. Use stage 99 so migrate never generates an assessment for the stale record.
          stale = create(:hmis_employment_education, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 99)
          intake_assessment.form_processor.update!(employment_education: stale)
          entry_records.find { |r| r.instance_of?(Hmis::Hud::EmploymentEducation) }.destroy!

          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)

          # MigrateAssessmentsJob cleared the stale reference
          expect(intake_assessment.reload.form_processor.employment_education).to be_nil
        end

        it 'reconciles an existing exit assessment in place, taking assessment_date from the Exit record' do
          exit_records = records_by_data_collaction_stage[3]
          exit_assessment = create(:hmis_custom_assessment, data_collection_stage: 3, assessment_date: 1.year.ago, enrollment: e1, data_source: ds1, client: c1)
          exit_assessment_id = exit_assessment.id
          form_processor_id = exit_assessment.form_processor.id
          expect(exit_assessment.form_processor.exit).to be_nil

          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)

          expect(e1.custom_assessments.exits.count).to eq(1)
          exit_assessment.reload
          expect(exit_assessment.id).to eq(exit_assessment_id)
          expect(exit_assessment.form_processor.id).to eq(form_processor_id)
          expect(attached_records(exit_assessment)).to contain_exactly(*exit_records)
          expect(exit_assessment.assessment_date).to eq(e1.exit.exit_date)
        end

        it 'leaves an in-progress (WIP) intake untouched and does not create a second intake' do
          intake_assessment.update!(wip: true)
          wip_assessment_date = intake_assessment.assessment_date

          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)

          expect(e1.custom_assessments.where(data_collection_stage: 1).count).to eq(1)
          intake_assessment.reload
          expect(intake_assessment.wip).to eq(true)
          expect(intake_assessment.assessment_date).to eq(wip_assessment_date)
          expect(intake_assessment.date_created.to_date).to eq(Date.parse('2019-01-01'))
          expect(attached_records(intake_assessment)).to be_empty
        end

        it 'reconciles an existing annual (unique-by-information-date) assessment in place' do
          # Annual (stage 5) assessments are matched on assessment_date == the records' information_date,
          # so this exercises the unique_by_information_date key alignment (which intake tests do not exercise).
          annual_date = 6.months.ago.to_date
          annual_assessment = create(
            :hmis_custom_assessment,
            data_collection_stage: 5,
            assessment_date: annual_date,
            enrollment: e1,
            data_source: ds1,
            client: c1,
          )
          annual_assessment_id = annual_assessment.id
          form_processor_id = annual_assessment.form_processor.id
          expect(annual_assessment.form_processor.income_benefit).to be_nil

          # Newly-available annual records sharing the assessment's information_date
          annual_income_benefit = create(:hmis_income_benefit, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 5, information_date: annual_date)
          annual_health_and_dv = create(:hmis_health_and_dv, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 5, information_date: annual_date)

          Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)

          # No duplicate annual was created, and the record ids are preserved
          expect(e1.custom_assessments.where(data_collection_stage: 5).count).to eq(1)
          annual_assessment.reload
          expect(annual_assessment.id).to eq(annual_assessment_id) # unchanged
          expect(annual_assessment.form_processor.id).to eq(form_processor_id) # unchanged

          # The newly-available related records for the existing key are attached to the existing FormProcessor
          expect(annual_assessment.form_processor.income_benefit).to eq(annual_income_benefit)
          expect(annual_assessment.form_processor.health_and_dv).to eq(annual_health_and_dv)
        end

        it 'does not keep reconciled assessments in memory on the cached HUD users' do
          job = described_class.new
          job.perform(data_source_id: ds1.id, upsert: true)

          expect(assessments_held_by_cached_users(job).map(&:id)).not_to include(intake_assessment.id)
        end

        it 'leaves the existing assessment unchanged when the FormProcessor upsert fails' do
          original_user_id = intake_assessment.user_id
          original_date_updated = intake_assessment.date_updated
          # Sanity check that the fixture would otherwise be changed by the upsert
          expect(entry_records.map(&:date_created).min.to_date).not_to eq(Date.parse('2019-01-01'))

          allow(Hmis::Form::FormProcessor).to receive(:import).and_raise(ActiveRecord::StatementInvalid, 'simulated failure')

          expect do
            Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, upsert: true)
          end.to raise_error(ActiveRecord::StatementInvalid, /simulated failure/)

          intake_assessment.reload
          expect(intake_assessment.date_created.to_date).to eq(Date.parse('2019-01-01'))
          expect(intake_assessment.date_updated.to_fs(:db)).to eq(original_date_updated.to_fs(:db))
          expect(intake_assessment.user_id).to eq(original_user_id)
          expect(attached_records(intake_assessment)).to be_empty
        end
      end

      context 'when there is an ExitDate and another record with earlier information date' do
        let!(:today) { Date.current }
        let!(:exit) { create(:hmis_hud_exit, exit_date: today - 2.weeks, enrollment: e1) }
        let!(:income_benefit) { create(:hmis_income_benefit, enrollment: e1, data_collection_stage: 3, information_date: today - 3.weeks) }
        let!(:records_by_data_collaction_stage) { nil }

        it 'prefers ExitDate over other information date' do
          expect do
            Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)
          end.to change(Hmis::Hud::CustomAssessment.exits, :count).from(0).to(1)

          exit_assessment = Hmis::Hud::CustomAssessment.exits.sole
          expect(exit_assessment.assessment_date).to eq(exit.exit_date)
        end
      end
    end

    describe 'when generate_empty_intakes: true' do
      it 'generates a synthetic intake for a non-wip enrollment with no records' do
        e2 = create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: c1)
        expect(e2.intake_assessment).to be_nil
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, generate_empty_intakes: true)
        e2.reload
        expect(e2.intake_assessment).not_to be_nil
        expect(e2.intake_assessment.in_progress?).to eq(false)
        expect(e2.intake_assessment.assessment_date).to eq(e2.entry_date)
        expect(e2.intake_assessment.form_processor).not_to be_nil

        # e1 should still only have 1 intake assessment, with the records present
        expect(e1.custom_assessments.where(data_collection_stage: 1).count).to eq(1)
        expect(e1.intake_assessment.form_processor.health_and_dv).to be_present
      end

      it 'works even if enrollment has a bad UserID' do
        enrollment = create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, UserID: 'a-non-existent-user-id')

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, generate_empty_intakes: true)
        expect(enrollment.reload.intake_assessment).to be_present
      end

      it 'works even if enrollment is missing UserID' do
        enrollment = create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: c1)
        enrollment.UserID = nil
        enrollment.save!(validate: false)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, generate_empty_intakes: true)
        expect(enrollment.reload.intake_assessment).to be_present
      end

      it 'does not generate for wip enrollment' do
        enrollment = create(:hmis_hud_wip_enrollment, data_source: ds1, project: p1, client: c1)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, generate_empty_intakes: true)
        expect(enrollment.reload.intake_assessment).to be_nil
      end
    end

    describe 'bad data' do
      it 'doesnt create a second intake assessment' do
        # Create a second IncomeBenefit record at Entry that has a different information date
        create(:hmis_income_benefit, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 1, information_date: 1.week.ago)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)

        expect(e1.custom_assessments.intakes.count).to eq(1)
      end

      it 'deletes dangling records if specified (duplicates)' do
        dup1 = create(:hmis_income_benefit, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 1, information_date: 1.week.ago, date_created: 2.month.ago, date_updated: 2.months.ago)
        dup2 = create(:hmis_income_benefit, data_source: ds1, enrollment: e1, client: c1, data_collection_stage: 1, information_date: 1.week.ago, date_created: 3.months.ago, date_updated: 3.months.ago)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, delete_dangling_records: true)

        expect(e1.custom_assessments.intakes.count).to eq(1)

        [dup1, dup2].each(&:reload)
        expect(dup1.date_deleted).to be_present
        expect(dup2.date_deleted).to be_present
      end

      it 'deletes dangling records if specified (exit dcs on open en)' do
        # Remove exit for e1
        e1.exit.destroy

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, delete_dangling_records: true)

        expect(e1.custom_assessments.intakes.count).to eq(1)
        expect(e1.custom_assessments.exits.count).to eq(0) # no exit assessment created

        # Exit-related records should all be deleted
        records_by_data_collaction_stage[3].each(&:reload).each do |record|
          expect(record.date_deleted).to be_present, record.class.name
        end
      end

      it 'prefers specific source hash for duplicate records' do
        education_status1 = records_by_data_collaction_stage[1].find { |record| record.instance_of?(Hmis::Hud::YouthEducationStatus) }
        # create a duplicate record that is older, but has the preferred hash
        education_status2 = create(:hmis_youth_education_status, source_hash: 'PREFERRED_HASH', date_created: education_status1.date_updated - 1.day, **education_status1.slice(:data_source, :enrollment, :client, :data_collection_stage, :information_date, :date_created))

        # without hash preference, it should choose education_status1
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)
        expect(e1.custom_assessments.intakes.first.form_processor.youth_education_status).to eq(education_status1)

        # with hash preference, it should choose education_status2
        e1.custom_assessments.intakes.first.destroy!
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, delete_dangling_records: true, preferred_source_hash: 'PREFERRED_HASH')

        expect(e1.custom_assessments.intakes.count).to eq(1)
        expect(e1.custom_assessments.intakes.first.form_processor.youth_education_status).to eq(education_status2)

        education_status1.reload
        expect(education_status1.date_deleted).to be_present
      end

      it 'attaches record to exit assessment even if the information date is null' do
        health_and_dv = records_by_data_collaction_stage[3].find { |record| record.instance_of?(Hmis::Hud::HealthAndDv) }
        health_and_dv.update(information_date: nil)

        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id)

        expect(e1.custom_assessments.exits.count).to eq(1)
        expect(e1.custom_assessments.exits.first.form_processor.health_and_dv).to eq(health_and_dv)
      end

      it 'does not generate an empty intake assessment if there is an existing, invalid one' do
        e2 = create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, entry_date: 1.week.from_now)
        expect(e2.intake_assessment).to be_nil
        create(:hmis_income_benefit, data_source: ds1, enrollment: e2, client: c1, data_collection_stage: 1, information_date: 1.week.ago)
        c1.destroy! # Deleting the client causes this assessment to be invalid
        Hmis::MigrateAssessmentsJob.perform_now(data_source_id: ds1.id, generate_empty_intakes: true)
        e2.reload
        expect(e2.intake_assessment).to be_nil, 'An empty intake assessment should not be generated if the assessment is invalid'
      end
    end
  end
end
