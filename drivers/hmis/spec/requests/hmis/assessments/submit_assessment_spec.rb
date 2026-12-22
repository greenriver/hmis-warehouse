###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../login_and_permissions'
require_relative '../../../support/hmis_base_setup'

RSpec.describe Hmis::GraphqlController, type: :request do
  include_context 'hmis base setup'
  let!(:access_control) { create_access_control(hmis_user, p1) }
  let!(:c1) { create :hmis_hud_client, data_source: ds1, user: u1 }
  let!(:e1) { create :hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, user: u1, entry_date: 2.weeks.ago }
  let!(:fd1) { create(:hmis_form_definition, data_source: ds1, generate_cdeds: true) }
  let!(:fi1) { create :hmis_form_instance, definition: fd1, entity: p1 }

  before(:each) do
    hmis_login(user)
  end

  let(:hud_user) { Hmis::Hud::User.from_user(hmis_user) }
  let!(:other_user) { create(:user, first_name: 'someone', last_name: 'else') }
  let!(:other_hmis_user) { other_user.related_hmis_user(ds1) }
  let!(:other_ac) { create_access_control(other_user, p1) }
  let(:other_hud_user) { Hmis::Hud::User.from_user(other_hmis_user) }

  let(:test_assessment_date) { e1.entry_date.strftime('%Y-%m-%d') }
  let(:test_input) do
    {
      enrollment_id: e1.id.to_s,
      form_definition_id: fd1.id,
      values: { 'linkid_date' => test_assessment_date },
      hud_values: { 'assessmentDate' => test_assessment_date },
    }
  end

  let(:mutation) do
    <<~GRAPHQL
      mutation SubmitAssessment($input: SubmitAssessmentInput!) {
        submitAssessment(input: $input) {
          assessment {
            #{scalar_fields(Types::HmisSchema::Assessment)}
            enrollment {
              id
            }
            user {
              id
            }
            client {
              id
            }
          }
          #{error_fields}
        }
      }
    GRAPHQL
  end

  describe 'Submitting a form for the first time' do
    it 'should create assessment successfully' do
      response, result = post_graphql(input: { input: test_input }) { mutation }
      assessment = result.dig('data', 'submitAssessment', 'assessment')
      errors = result.dig('data', 'submitAssessment', 'errors')

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result&.inspect
        expect(errors).to be_empty
        expect(assessment['id']).to be_present
        expect(assessment['assessmentDate']).to eq(test_assessment_date)
        expect(e1.custom_assessments.count).to eq(1)
        expect(e1.custom_assessments.in_progress.count).to eq(0)
        expect(e1.custom_assessments.first.enrollment_id).to eq(e1.enrollment_id)
        expect(e1.custom_assessments.first.created_by_hud_user).to eq(hud_user)
        expect(e1.custom_assessments.first.updated_by_hud_user).to eq(hud_user)
      end
    end

    describe 'with a destination warehouse client' do
      let!(:destination_data_source) { create :destination_data_source }
      before do
        allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true)
        # creates warehouse clients
        GrdaWarehouse::Tasks::IdentifyDuplicates.new.run!
        # mark clean
        Hmis::Ce::ChangeMarker.mark_processed(Hmis::Ce::ChangeMarker.all)
      end
      it 'marks the client as dirty' do
        destination_client = GrdaWarehouse::Hud::Client.find(c1.destination_client.id) # so trackable sti matches STI
        expect do
          response, result = post_graphql(input: { input: test_input }) { mutation }
          expect(response.status).to eq(200), result&.inspect
          expect(result.dig('data', 'submitAssessment', 'errors')).to be_empty
        end.to change { Hmis::Ce::ChangeMarker.dirty.where(trackable: destination_client).count }.by(1)
      end
    end
  end

  it 'stores the project group slugs on the submitted assessment' do
    create(:hmis_project_group, data_source: ds1, slug: 'alpha', with_projects: [p1])

    response, result = post_graphql(input: { input: test_input }) { mutation }

    expect(response.status).to eq(200), result&.inspect
    assessment = Hmis::Hud::CustomAssessment.find(result.dig('data', 'submitAssessment', 'assessment', 'id'))
    expect(assessment.form_processor.project_group_slugs).to eq(['alpha'])
  end

  it 'stores no project group slugs when only validating' do
    create(:hmis_project_group, data_source: ds1, slug: 'alpha', with_projects: [p1])
    assessment = create(:hmis_custom_assessment, data_source: ds1, enrollment: e1, assessment_date: e1.entry_date)
    input = test_input.merge(assessment_id: assessment.id, validate_only: true)

    response, result = post_graphql(input: { input: input }) { mutation }

    expect(response.status).to eq(200), result&.inspect
    expect(result.dig('data', 'submitAssessment', 'errors')).to be_empty
    expect(assessment.form_processor.reload.project_group_slugs).to be_nil
  end

  describe 'Re-Submitting a form that has already been submitted' do
    let!(:a1) { create :hmis_custom_assessment, data_source: ds1, enrollment: e1, assessment_date: e1.entry_date, user: hud_user, created_by_hud_user: hud_user, updated_by_hud_user: hud_user }
    let(:new_assessment_date) { (e1.entry_date + 1.week).strftime('%Y-%m-%d') }
    let!(:new_input) do
      {
        assessment_id: a1.id,
        enrollment_id: a1.enrollment.id,
        form_definition_id: fd1.id,
        values: { 'linkid_date' => new_assessment_date },
        hud_values: { 'assessmentDate' => new_assessment_date },
      }
    end

    it 'should update assessment successfully' do
      expect(e1.custom_assessments.count).to eq(1)
      response, result = post_graphql(input: { input: new_input }) { mutation }
      assessment = result.dig('data', 'submitAssessment', 'assessment')
      errors = result.dig('data', 'submitAssessment', 'errors')

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result&.inspect
        expect(errors).to be_empty
        expect(assessment['id']).to be_present
        expect(assessment['assessmentDate']).to eq(new_assessment_date)
        expect(e1.custom_assessments.count).to eq(1)
        expect(e1.custom_assessments.in_progress.count).to eq(0)
      end
    end

    context 'when assessment is updated by a different user' do
      before(:each) do
        hmis_logout
        hmis_login(other_user)
      end

      it 'should update updated_by, but not created_by' do
        assmt = e1.custom_assessments.sole
        expect(assmt.created_by_hud_user).to eq(hud_user)
        expect(assmt.updated_by_hud_user).to eq(hud_user)
        expect do
          response, result = post_graphql(input: { input: new_input }) { mutation }
          expect(response.status).to eq(200), result.inspect
          assmt.reload
        end.to change(assmt, :user).from(hud_user).to(other_hud_user).
          and change(assmt, :updated_by_hud_user).from(hud_user).to(other_hud_user).
          and not_change(assmt, :created_by_hud_user)
      end
    end
  end

  describe 'Submitting a form that was previously saved as WIP' do
    it 'should update and submit assessment successfully' do
      a1_wip = create(:hmis_wip_custom_assessment, data_source: ds1, enrollment: e1, assessment_date: e1.entry_date)
      expect(e1.custom_assessments.in_progress.count).to eq(1)

      new_assessment_date = (e1.entry_date + 1.week).strftime('%Y-%m-%d')
      input = {
        assessment_id: a1_wip.id,
        enrollment_id: a1_wip.enrollment.id,
        form_definition_id: fd1.id,
        values: { 'linkid_date' => new_assessment_date },
        hud_values: { 'assessmentDate' => new_assessment_date },
      }
      response, result = post_graphql(input: { input: input }) { mutation }
      assessment = result.dig('data', 'submitAssessment', 'assessment')
      errors = result.dig('data', 'submitAssessment', 'errors')

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result&.inspect
        expect(errors).to be_empty
        expect(assessment).to be_present
        expect(assessment['enrollment']).to be_present
        expect(assessment['assessmentDate']).to eq(new_assessment_date)
        expect(assessment['inProgress']).to eq(false)
        expect(e1.custom_assessments.count).to eq(1)
        expect(e1.custom_assessments.in_progress.count).to eq(0)
      end
    end

    it 'should not save if there were unconfirmed warnings' do
      a1_wip = create(:hmis_wip_custom_assessment, data_source: ds1, enrollment: e1, assessment_date: e1.entry_date)
      expect(e1.custom_assessments.in_progress.count).to eq(1)

      new_assessment_date = (e1.entry_date + 5.days).strftime('%Y-%m-%d')
      input = {
        assessment_id: a1_wip.id,
        enrollment_id: a1_wip.enrollment.id,
        form_definition_id: fd1.id,
        values: { 'linkid_date' => new_assessment_date, 'linkid_choice' => nil },
        hud_values: { 'assessmentDate' => new_assessment_date, 'fieldTwo' => nil },
      }
      response, result = post_graphql(input: { input: input }) { mutation }
      assessment = result.dig('data', 'submitAssessment', 'assessment')
      errors = result.dig('data', 'submitAssessment', 'errors')

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result&.inspect
        expect(errors).to contain_exactly(a_hash_including('severity' => 'warning', 'type' => 'data_not_collected'))
        expect(assessment).to be_nil

        # It is still WIP, and fields should NOT have been updated
        a1_wip.reload
        expect(a1_wip.in_progress?).to eq(true)
        expect(a1_wip.assessment_date).not_to eq(Date.parse(new_assessment_date))
        expect(a1_wip.form_processor.values).not_to include(**input[:values])
        expect(a1_wip.form_processor.hud_values).not_to include(**input[:hud_values])
      end
    end
  end

  describe 'For exit assessment' do
    let(:today) { Date.current }
    let(:fd1) { create(:hmis_exit_assessment_definition, data_source: ds1) }
    let(:test_input) do
      {
        enrollment_id: e1.id.to_s,
        form_definition_id: fd1.id.to_s,
        values: {
          'exit_date' => today.to_fs(:db),
          'exit_destination' => 'NO_EXIT_INTERVIEW_COMPLETED',
        },
        hud_values: {
          'Exit.exitDate' => today.to_fs(:db),
          'Exit.destination' => 'NO_EXIT_INTERVIEW_COMPLETED',
        },
      }
    end

    describe 'for enrollment with an invalid entry/exit date' do
      let!(:e1_exit) { create :hmis_hud_exit, data_source: ds1, enrollment: e1, client: e1.client }
      before(:each) do
        e1_exit.exit_date = e1.entry_date - 1.day
        e1_exit.save!(validate: false)
      end

      it 'Should allow correction' do
        response, result = post_graphql(input: { input: test_input }) { mutation }
        errors = result.dig('data', 'submitAssessment', 'errors')
        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(errors).to be_empty
        end
      end
    end

    describe 'on project that has ended' do
      before(:each) { p1.update!(operating_end_date: today - 1.day) }
      it 'should be invalid' do
        response, result = post_graphql(input: { input: test_input }) { mutation }
        expect(response.status).to eq(200), result.inspect
        errors = result.dig('data', 'submitAssessment', 'errors')
        expected = Hmis::Hud::Validators::BaseValidator.after_project_end_message(p1.operating_end_date)
        expect(errors).to contain_exactly(a_hash_including('message' => expected))
      end
    end

    describe 'on project that has not started' do
      before(:each) { p1.update!(operating_start_date: today + 1.day) }
      it 'should be invalid' do
        response, result = post_graphql(input: { input: test_input }) { mutation }
        expect(response.status).to eq(200), result.inspect
        errors = result.dig('data', 'submitAssessment', 'errors')
        expected = Hmis::Hud::Validators::BaseValidator.before_project_start_message(p1.operating_start_date)
        expect(errors).to contain_exactly(a_hash_including('message' => expected))
      end
    end

    # regression test for validation error being duplicated
    context 'where proposed exit date is before entry date' do
      let(:today) { 1.week.ago } # update test_input
      before(:each) { e1.update!(entry_date: 2.days.ago) }
      it 'should error if exit date is before entry date' do
        response, result = post_graphql(input: { input: test_input }) { mutation }
        expect(response.status).to eq(200), result.inspect
        errors = result.dig('data', 'submitAssessment', 'errors')
        expected = Hmis::Hud::Validators::BaseValidator.before_entry_message(e1.entry_date)
        expect(errors).to contain_exactly(a_hash_including('message' => expected))
      end
    end
  end

  describe 'Validity tests' do
    let!(:e1_exit) { create :hmis_hud_exit, data_source: ds1, enrollment: e1, client: e1.client }
    before(:each) { e1_exit.update(exit_date: 3.days.ago) }

    it 'should error if assessment doesn\'t exist' do
      expect_gql_error post_graphql(input: { input: test_input.merge(assessment_id: '999') }) { mutation }
    end

    it 'should error if form definition is draft' do
      draft = create(:hmis_form_definition, version: 2, status: Hmis::Form::Definition::DRAFT, identifier: fd1.identifier)
      expect_gql_error post_graphql(input: { input: test_input.merge(form_definition_id: draft.id) }) { mutation }
    end

    it 'should error if the user lacks permission to edit the enrollment' do
      remove_permissions(access_control, :can_edit_enrollments)
      expect_gql_error post_graphql(input: { input: test_input }) { mutation }
    end

    [
      [
        'should return an error if a required field is missing',
        ->(input) {
          input.merge(
            hud_values: { **input[:hud_values], 'fieldOne' => nil },
            values: { **input[:values], 'linkid_required' => nil },
          )
        },
        {
          'fullMessage' => 'The Required Field must exist',
          'attribute' => 'fieldOne',
          'readableAttribute' => 'The Required Field',
          'type' => 'required',
          'severity' => 'error',
        },
      ],
      [
        'should return warning for data not collected',
        ->(input) {
          input.merge(
            hud_values: { **input[:hud_values], 'fieldTwo': 'DATA_NOT_COLLECTED' },
            values: { **input[:values], 'linkid_choice' => nil },
          )
        },
        {
          'fullMessage' => 'Choice field is empty',
          'attribute' => 'fieldTwo',
          'readableAttribute' => 'Choice field',
          'type' => 'data_not_collected',
          'severity' => 'warning',
        },
      ],
    ].each do |test_name, input_proc, *expected_errors|
      it test_name do
        input = input_proc.call(test_input)
        response, result = post_graphql(input: { input: input }) { mutation }
        errors = result.dig('data', 'submitAssessment', 'errors')
        aggregate_failures 'checking response' do
          expect(response.status).to eq(200), result.inspect
          expect(errors).to match(expected_errors.map { |h| a_hash_including(**h) })
        end
      end
    end

    [
      [
        'should error if assessment date is missing',
        nil,
        {
          'fullMessage' => 'Assessment Date must exist',
          'type' => 'required',
          'severity' => 'error',
        },
      ],
      [
        'should error if assessment date is before entry date',
        3.weeks.ago,
        {
          'message' => Hmis::Hud::Validators::BaseValidator.before_entry_message(2.weeks.ago),
          'type' => 'out_of_range',
          'severity' => 'error',
        },
      ],
      [
        'should error if assessment date is after exit date',
        1.day.ago,
        {
          'message' => Hmis::Hud::Validators::BaseValidator.after_exit_message(3.days.ago),
          'type' => 'out_of_range',
          'severity' => 'error',
        },
      ],
      [
        'should error if assessment date is in the future',
        Date.current + 5.days,
        {
          'message' => Hmis::Hud::Validators::BaseValidator.future_message,
          'severity' => 'error',
        },
      ],
      [
        'should error if assessment date is >20 years ago',
        25.years.ago,
        {
          'message' => Hmis::Hud::Validators::BaseValidator.over_twenty_years_ago_message,
          'severity' => 'error',
        },
      ],
      [
        'should warn if assessment date is >30 days ago',
        2.months.ago,
        {
          'message' => Hmis::Hud::Validators::BaseValidator.before_entry_message(2.weeks.ago),
          'severity' => 'error',
        },
        {
          'message' => Hmis::Hud::Validators::BaseValidator.over_thirty_days_ago_message,
          'severity' => 'warning',
        },
      ],
    ].each do |test_name, date, *expected_errors|
      it test_name do
        input = test_input.merge(
          hud_values: { 'assessmentDate' => date&.strftime('%Y-%m-%d') },
          values: { 'linkid_date' => date&.strftime('%Y-%m-%d') },
        )
        response, result = post_graphql(input: { input: input }) { mutation }
        errors = result.dig('data', 'submitAssessment', 'errors')
        expect(response.status).to eq(200), result&.inspect

        expected_match = expected_errors.map do |attrs|
          attrs = attrs.merge(
            'readableAttribute' => 'Assessment Date',
            'attribute' => 'assessmentDate',
            'linkId' => 'linkid_date',
          )
          a_hash_including(attrs)
        end
        expect(errors).to contain_exactly(*expected_match)
      end
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
