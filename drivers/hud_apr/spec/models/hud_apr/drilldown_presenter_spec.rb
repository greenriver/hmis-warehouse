###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HudApr::DrilldownPresenter, type: :model do
  let(:user) { create(:user) }
  let(:report) { create(:hud_reports_report_instance, user: user) }
  let(:allow_policy) { GrdaWarehouse::AuthPolicies::AllowPiiPolicy.instance }
  let(:deny_policy) { GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance }

  let(:record) do
    create(:hud_report_apr_client,
           report_instance: report,
           first_name: 'Jane',
           last_name: 'Smith',
           personal_id: 'P123',
           destination_client_id: 42,
           ssn: '123-45-6789',
           age: 35,
           dob: Date.new(1990, 6, 15),
           dob_quality: 1,
           sex: 1,
           veteran_status: 0,
           relationship_to_hoh: 1,
           first_date_in_program: Date.new(2026, 1, 1),
           last_date_in_program: Date.new(2026, 3, 15),
           head_of_household: true,
           destination: 435,
           project_type: 1,
           domestic_violence: 0,
           currently_fleeing: 0,
           prior_living_situation: 116,
           mental_health_problem: 1,
           hiv_aids: 0,
           income_from_any_source_at_start: 1,
           income_sources_at_start: { 'Earned' => 500, 'SSI' => 200 },
           household_members: ['Jane Smith', 'John Smith'])
  end

  let(:scope) { HudApr::Fy2020::AprClient.where(id: record.id) }

  before do
    allow(user).to receive(:reporting_policy_for_project).and_return(allow_policy)
  end

  describe '#headers' do
    it 'returns all enrollment fields when no question is specified' do
      presenter = described_class.new(scope, report, user)
      headers = presenter.headers

      expect(headers.keys).to match_array(presenter.send(:enrollment_fields).keys)
    end

    it 'returns all fields with a warning for an unmapped question' do
      expect(Rails.logger).to receive(:warn).with(/No field mapping for "Question 99"/)

      presenter = described_class.new(scope, report, user, question: 'Question 99')
      all_presenter = described_class.new(scope, report, user)

      expect(presenter.headers).to eq(all_presenter.headers)
    end
  end

  describe '#fields_for_question' do
    it 'returns the exact expected fields for each question' do
      expected = {
        'Question 4' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'project_type', 'project_tracking_method'],
        'Question 5' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'age', 'dob', 'parenting_youth', 'veteran_status', 'chronically_homeless', 'date_homeless', 'times_homeless', 'months_homeless'],
        'Question 6' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'ssn', 'name_quality', 'dob_quality', 'ssn_quality', 'race_multi', 'sex', 'veteran_status', 'relationship_to_hoh', 'enrollment_coc', 'disabling_condition', 'indefinite_and_impairs', 'developmental_disability', 'hiv_aids', 'physical_disability', 'chronic_disability', 'mental_health_problem', 'substance_abuse', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'destination', 'housing_assessment', 'prior_living_situation', 'project_type', 'project_tracking_method', 'enrollment_created', 'exit_created', 'date_of_last_bed_night', 'date_to_street'],
        'Question 7' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 8' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 9' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 10' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'sex', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'age', 'dob', 'project_type', 'project_tracking_method'],
        'Question 11' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'age', 'dob', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 12' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'race_multi', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 13' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'mental_health_problem', 'mental_health_problem_entry', 'mental_health_problem_exit', 'mental_health_problem_latest', 'alcohol_abuse_entry', 'alcohol_abuse_exit', 'alcohol_abuse_latest', 'drug_abuse_entry', 'drug_abuse_exit', 'drug_abuse_latest', 'chronic_disability', 'chronic_disability_entry', 'chronic_disability_exit', 'chronic_disability_latest', 'hiv_aids', 'hiv_aids_entry', 'hiv_aids_exit', 'hiv_aids_latest', 'developmental_disability', 'developmental_disability_entry', 'developmental_disability_exit', 'developmental_disability_latest', 'physical_disability', 'physical_disability_entry', 'physical_disability_exit', 'physical_disability_latest', 'substance_abuse', 'substance_abuse_entry', 'substance_abuse_exit', 'substance_abuse_latest', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 14' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'domestic_violence', 'currently_fleeing', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 15' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'destination', 'housing_assessment', 'prior_living_situation', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in'],
        'Question 16' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'age', 'dob', 'project_type', 'project_tracking_method'],
        'Question 17' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'age', 'dob', 'project_type', 'project_tracking_method'],
        'Question 18' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'age', 'dob', 'project_type', 'project_tracking_method'],
        'Question 19' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'age', 'dob', 'mental_health_problem', 'mental_health_problem_entry', 'mental_health_problem_exit', 'mental_health_problem_latest', 'alcohol_abuse_entry', 'alcohol_abuse_exit', 'alcohol_abuse_latest', 'drug_abuse_entry', 'drug_abuse_exit', 'drug_abuse_latest', 'chronic_disability', 'chronic_disability_entry', 'chronic_disability_exit', 'chronic_disability_latest', 'hiv_aids', 'hiv_aids_entry', 'hiv_aids_exit', 'hiv_aids_latest', 'developmental_disability', 'developmental_disability_entry', 'developmental_disability_exit', 'developmental_disability_latest', 'physical_disability', 'physical_disability_entry', 'physical_disability_exit', 'physical_disability_latest', 'substance_abuse', 'substance_abuse_entry', 'substance_abuse_exit', 'substance_abuse_latest', 'project_type', 'project_tracking_method'],
        'Question 20' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'age', 'dob', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 21' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'insurance_from_any_source_at_start', 'insurance_from_any_source_at_annual_assessment', 'insurance_from_any_source_at_exit', 'project_type', 'project_tracking_method'],
        'Question 22' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'destination', 'housing_assessment', 'prior_living_situation', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 23' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'destination', 'housing_assessment', 'prior_living_situation', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'project_type', 'project_tracking_method'],
        'Question 24' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'annual_assessment_expected', 'housing_assessment', 'ce_assessment_date', 'ce_assessment_type', 'ce_assessment_prioritization_status', 'destination', 'prior_living_situation'],
        'Question 25' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'veteran_status', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'sex', 'age', 'dob', 'mental_health_problem', 'mental_health_problem_entry', 'mental_health_problem_exit', 'mental_health_problem_latest', 'alcohol_abuse_entry', 'alcohol_abuse_exit', 'alcohol_abuse_latest', 'drug_abuse_entry', 'drug_abuse_exit', 'drug_abuse_latest', 'chronic_disability', 'chronic_disability_entry', 'chronic_disability_exit', 'chronic_disability_latest', 'hiv_aids', 'hiv_aids_entry', 'hiv_aids_exit', 'hiv_aids_latest', 'developmental_disability', 'developmental_disability_entry', 'developmental_disability_exit', 'developmental_disability_latest', 'physical_disability', 'physical_disability_entry', 'physical_disability_exit', 'physical_disability_latest', 'substance_abuse', 'substance_abuse_entry', 'substance_abuse_exit', 'substance_abuse_latest', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'destination', 'housing_assessment', 'prior_living_situation', 'project_type', 'project_tracking_method'],
        'Question 26' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'chronically_homeless', 'date_homeless', 'times_homeless', 'months_homeless', 'sex', 'age', 'dob', 'mental_health_problem', 'mental_health_problem_entry', 'mental_health_problem_exit', 'mental_health_problem_latest', 'alcohol_abuse_entry', 'alcohol_abuse_exit', 'alcohol_abuse_latest', 'drug_abuse_entry', 'drug_abuse_exit', 'drug_abuse_latest', 'chronic_disability', 'chronic_disability_entry', 'chronic_disability_exit', 'chronic_disability_latest', 'hiv_aids', 'hiv_aids_entry', 'hiv_aids_exit', 'hiv_aids_latest', 'developmental_disability', 'developmental_disability_entry', 'developmental_disability_exit', 'developmental_disability_latest', 'physical_disability', 'physical_disability_entry', 'physical_disability_exit', 'physical_disability_latest', 'substance_abuse', 'substance_abuse_entry', 'substance_abuse_exit', 'substance_abuse_latest', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'project_type', 'project_tracking_method'],
        'Question 27' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'age', 'dob', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'sex', 'mental_health_problem', 'mental_health_problem_entry', 'mental_health_problem_exit', 'mental_health_problem_latest', 'alcohol_abuse_entry', 'alcohol_abuse_exit', 'alcohol_abuse_latest', 'drug_abuse_entry', 'drug_abuse_exit', 'drug_abuse_latest', 'chronic_disability', 'chronic_disability_entry', 'chronic_disability_exit', 'chronic_disability_latest', 'hiv_aids', 'hiv_aids_entry', 'hiv_aids_exit', 'hiv_aids_latest', 'developmental_disability', 'developmental_disability_entry', 'developmental_disability_exit', 'developmental_disability_latest', 'physical_disability', 'physical_disability_entry', 'physical_disability_exit', 'physical_disability_latest', 'substance_abuse', 'substance_abuse_entry', 'substance_abuse_exit', 'substance_abuse_latest', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'destination', 'housing_assessment', 'prior_living_situation', 'project_type', 'project_tracking_method'],
      }

      expected.each do |question, fields|
        presenter = described_class.new(scope, report, user, question: question)
        actual = presenter.headers.keys

        expect(actual).to match_array(fields), -> {
          missing = fields - actual
          extra = actual - fields
          parts = []
          parts << "missing: #{missing.join(', ')}" if missing.any?
          parts << "extra: #{extra.join(', ')}" if extra.any?
          "#{question} field mismatch — #{parts.join('; ')}"
        }
      end
    end

    it 'only references groups that exist on at least one field' do
      presenter = described_class.new(scope, report, user)
      known_groups = presenter.send(:enrollment_fields).values.flat_map(&:groups).uniq.to_set

      presenter.send(:extra_fields).each do |question, groups|
        all_groups = ([:common] + groups).uniq
        unknown = all_groups.reject { |g| known_groups.include?(g) }
        expect(unknown).to be_empty, "#{question} references unknown groups: #{unknown.join(', ')}"
      end
    end
  end

  describe '#display_value' do
    let(:presenter) { described_class.new(scope, report, user, format: format) }
    let(:format) { :html }

    context 'HUD integer-to-label transforms' do
      it 'transforms destination codes' do
        val = presenter.display_value(record, 'destination')
        expect(val).to be_a(String)
        expect(val).not_to eq('435')
      end

      it 'transforms veteran_status codes' do
        val = presenter.display_value(record, 'veteran_status')
        expect(val).to be_a(String)
        expect(val).not_to eq('0')
      end

      it 'transforms relationship_to_hoh codes' do
        val = presenter.display_value(record, 'relationship_to_hoh')
        expect(val).to be_a(String)
        expect(val).not_to eq('1')
      end

      it 'transforms prior_living_situation codes' do
        val = presenter.display_value(record, 'prior_living_situation')
        expect(val).to be_a(String)
        expect(val).not_to eq('116')
      end

      it 'transforms project_type codes' do
        val = presenter.display_value(record, 'project_type')
        expect(val).to be_a(String)
      end

      it 'transforms sex codes' do
        val = presenter.display_value(record, 'sex')
        expect(val).to be_a(String)
      end

      it 'transforms dob_quality codes' do
        val = presenter.display_value(record, 'dob_quality')
        expect(val).to be_a(String)
        expect(val).not_to eq('1')
      end
    end

    context 'not_collected nil-to-99 fallback' do
      it 'treats nil as Data not collected for fields with not_collected flag' do
        record.update!(destination: nil)
        val = presenter.display_value(record, 'destination')
        expect(val).to be_present
      end
    end

    context 'boolean values' do
      it 'renders booleans with content_tag in HTML' do
        val = presenter.display_value(record, 'head_of_household')
        expect(val).to include('icon-checkmark')
      end

      it 'renders booleans as plain text in Excel' do
        xlsx_presenter = described_class.new(scope, report, user, format: :xlsx)
        val = xlsx_presenter.display_value(record, 'head_of_household')
        expect(val).to eq('Yes')
      end
    end

    context 'complex values' do
      it 'renders Hash values as formatted list in HTML' do
        val = presenter.display_value(record, 'income_sources_at_start')
        expect(val).to include('Earned')
        expect(val).to include('500')
        expect(val).to include('<ul')
      end

      it 'renders Hash values as newline-separated in Excel' do
        xlsx_presenter = described_class.new(scope, report, user, format: :xlsx)
        val = xlsx_presenter.display_value(record, 'income_sources_at_start')
        expect(val).to include('Earned')
        expect(val).to include("\n")
      end

      it 'renders Array values as list in HTML' do
        val = presenter.display_value(record, 'household_members')
        expect(val).to include('<ul')
        expect(val).to include('Jane Smith')
      end

      it 'renders Array values as newline-separated in Excel' do
        xlsx_presenter = described_class.new(scope, report, user, format: :xlsx)
        val = xlsx_presenter.display_value(record, 'household_members')
        expect(val).to include("Jane Smith\nJohn Smith")
      end
    end

    context 'PII masking' do
      it 'shows PII when policy allows' do
        expect(presenter.display_value(record, 'first_name')).to eq('Jane')
        expect(presenter.display_value(record, 'last_name')).to eq('Smith')
        expect(presenter.display_value(record, 'ssn')).to eq('123-45-6789')
        expect(presenter.display_value(record, 'dob')).to eq(Date.new(1990, 6, 15))
      end

      it 'masks PII when policy denies' do
        allow(user).to receive(:reporting_policy_for_project).and_return(deny_policy)

        expect(presenter.display_value(record, 'first_name')).to eq('Redacted')
        expect(presenter.display_value(record, 'last_name')).to eq('Redacted')
        expect(presenter.display_value(record, 'ssn')).to eq('Redacted')
        expect(presenter.display_value(record, 'dob')).to eq('Redacted')
      end

      it 'masks HIV status when policy denies' do
        record.update!(hiv_aids: 1)
        allow(user).to receive(:reporting_policy_for_project).and_return(deny_policy)

        expect(presenter.display_value(record, 'hiv_aids')).to eq('Redacted')
      end
    end
  end

  describe 'HMIS client restriction' do
    let!(:hmis_ds) { create(:hmis_primary_data_source) }
    let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
    let!(:restricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Restricted', last_name: 'Client') }
    let!(:restricted_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Restricted', LastName: 'Client') }
    let!(:unrestricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Open', last_name: 'Client') }
    let!(:unrestricted_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Open', LastName: 'Client') }
    let!(:data_source) { create(:data_source_fixed_id) }
    let!(:organization) { create(:hud_organization, data_source: data_source) }
    let!(:project) { create(:grda_warehouse_hud_project, organization: organization, data_source: data_source) }

    let!(:restricted_record) do
      create(:hud_report_apr_client,
             report_instance: report,
             first_name: 'Restricted',
             last_name: 'Client',
             personal_id: 'P1',
             destination_client_id: restricted_destination_client.id,
             project_id: project.id,
             ssn: '111-11-1111',
             dob: Date.new(1990, 1, 1))
    end
    let!(:unrestricted_record) do
      create(:hud_report_apr_client,
             report_instance: report,
             first_name: 'Open',
             last_name: 'Client',
             personal_id: 'P2',
             destination_client_id: unrestricted_destination_client.id,
             project_id: project.id,
             ssn: '222-22-2222',
             dob: Date.new(1991, 2, 2))
    end
    let(:scope) { HudApr::Fy2020::AprClient.where(id: [restricted_record.id, unrestricted_record.id]) }

    before do
      GrdaWarehouse::WarehouseClient.create!(destination_id: restricted_destination_client.id, source_id: restricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: restricted_source_client.id.to_s)
      GrdaWarehouse::WarehouseClient.create!(destination_id: unrestricted_destination_client.id, source_id: unrestricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: unrestricted_source_client.id.to_s)
      restricted_source_client.mark_as_restricted!(user: hmis_user)
      # The outer describe block stubs reporting_policy_for_project wholesale (see the top-level
      # `before` above); restore the real implementation here so this test exercises the actual
      # mode-gating + restriction-wrapping logic, not the outer stub's fixed return value.
      allow(user).to receive(:reporting_policy_for_project).and_call_original
      allow(user).to receive(:policy_for).and_return(GrdaWarehouse::AuthPolicies::AllowPiiPolicy.instance)
    end

    it 'redacts the restricted client and leaves the unrestricted client intact' do
      presenter = described_class.new(scope, report, user)

      expect(presenter.display_value(restricted_record, 'first_name')).to eq('Redacted')
      expect(presenter.display_value(restricted_record, 'ssn')).to eq('Redacted')
      expect(presenter.display_value(restricted_record, 'dob')).to eq('Redacted')

      expect(presenter.display_value(unrestricted_record, 'first_name')).to eq('Open')
      expect(presenter.display_value(unrestricted_record, 'ssn')).to eq('222-22-2222')
      expect(presenter.display_value(unrestricted_record, 'dob')).to eq(Date.new(1991, 2, 2))
    end
  end
end

RSpec.describe HudApr::CeAprDrilldownPresenter, type: :model do
  let(:user) { create(:user) }
  let(:report) { create(:hud_reports_report_instance, user: user) }
  let(:record) { create(:hud_report_apr_client, report_instance: report) }
  let(:scope) { HudApr::Fy2020::AprClient.where(id: record.id) }

  before do
    allow(user).to receive(:reporting_policy_for_project).
      and_return(GrdaWarehouse::AuthPolicies::AllowPiiPolicy.instance)
  end

  describe '#extra_fields' do
    it 'returns the exact expected fields for each question' do
      expected = {
        'Question 5' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'age', 'dob', 'parenting_youth', 'veteran_status', 'chronically_homeless', 'date_homeless', 'times_homeless', 'months_homeless'],
        'Question 6' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'ssn', 'name_quality', 'dob_quality', 'ssn_quality', 'race_multi', 'sex', 'veteran_status', 'relationship_to_hoh', 'enrollment_coc', 'disabling_condition', 'indefinite_and_impairs', 'developmental_disability', 'hiv_aids', 'physical_disability', 'chronic_disability', 'mental_health_problem', 'substance_abuse', 'income_date_at_start', 'income_from_any_source_at_start', 'income_from_any_source_at_start_raw', 'income_sources_at_start', 'income_date_at_annual_assessment', 'annual_assessment_in_window', 'income_from_any_source_at_annual_assessment', 'income_from_any_source_at_annual_assessment_raw', 'income_sources_at_annual_assessment', 'income_date_at_exit', 'income_from_any_source_at_exit', 'income_from_any_source_at_exit_raw', 'income_sources_at_exit', 'income_total_at_start', 'income_total_at_annual_assessment', 'income_total_at_exit', 'non_cash_benefits_from_any_source_at_start', 'non_cash_benefits_from_any_source_at_annual_assessment', 'non_cash_benefits_from_any_source_at_exit', 'subsidy_information', 'destination', 'housing_assessment', 'prior_living_situation', 'project_type', 'project_tracking_method', 'enrollment_created', 'exit_created', 'date_of_last_bed_night', 'date_to_street'],
        'Question 7' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 8' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'parenting_youth', 'project_type', 'project_tracking_method'],
        'Question 9' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'head_of_household_id', 'display_household_id', 'household_type', 'household_members', 'move_in_date', 'time_to_move_in', 'date_to_street', 'approximate_time_to_move_in', 'ce_assessment_date', 'ce_assessment_type', 'ce_assessment_prioritization_status', 'ce_event_date', 'ce_event_event', 'ce_event_problem_sol_div_rr_result', 'ce_event_referral_case_manage_after', 'ce_event_referral_result', 'project_type', 'project_tracking_method'],
        'Question 10' => ['destination_client_id', 'personal_id', 'first_name', 'last_name', 'first_date_in_program', 'last_date_in_program', 'head_of_household', 'ce_assessment_date', 'ce_assessment_type', 'ce_assessment_prioritization_status', 'ce_event_date', 'ce_event_event', 'ce_event_problem_sol_div_rr_result', 'ce_event_referral_case_manage_after', 'ce_event_referral_result', 'project_type', 'project_tracking_method'],
      }

      expected.each do |question, fields|
        presenter = described_class.new(scope, report, user, question: question)
        actual = presenter.headers.keys

        expect(actual).to match_array(fields), -> {
          missing = fields - actual
          extra = actual - fields
          parts = []
          parts << "missing: #{missing.join(', ')}" if missing.any?
          parts << "extra: #{extra.join(', ')}" if extra.any?
          "#{question} field mismatch — #{parts.join('; ')}"
        }
      end
    end

    it 'only references groups that exist on at least one field' do
      presenter = described_class.new(scope, report, user)
      known_groups = presenter.send(:enrollment_fields).values.flat_map(&:groups).uniq.to_set

      presenter.send(:extra_fields).each do |question, groups|
        all_groups = ([:common] + groups).uniq
        unknown = all_groups.reject { |g| known_groups.include?(g) }
        expect(unknown).to be_empty, "#{question} references unknown groups: #{unknown.join(', ')}"
      end
    end
  end
end

RSpec.describe HudApr::DrilldownPresenter, 'household member DOBs', type: :model do
  let(:hoh_dob) { Date.new(1985, 5, 5) }
  let(:first_member_dob) { '1980-01-02' }
  let(:second_member_dob) { '2010-03-04' }
  let(:with_dob_role) { create(:role, can_view_projects: true, can_view_full_dob: true) }
  let(:without_dob_role) { create(:role, can_view_projects: true) }

  let!(:data_source) { create(:data_source_fixed_id) }
  let!(:organization) { create(:hud_organization, data_source: data_source) }
  let!(:project) { create(:grda_warehouse_hud_project, organization: organization, data_source: data_source) }
  let!(:hoh_client) { create(:grda_warehouse_hud_client) }
  let!(:first_member_client) { create(:grda_warehouse_hud_client) }
  let!(:second_member_client) { create(:grda_warehouse_hud_client) }

  def member_hash(client, dob, age:, **extra)
    { 'client_id' => client.id, 'dob' => dob, 'age' => age }.merge(extra.stringify_keys)
  end

  def unlinked_client_id
    create(:grda_warehouse_hud_client).id
  end

  def build_record(members)
    report = create(:hud_reports_report_instance, user: user)
    create(
      :hud_report_apr_client,
      report_instance: report,
      project_id: project.id,
      destination_client_id: hoh_client.id,
      dob: hoh_dob,
      household_members: members,
    ).reload
  end

  def presenter_for(record, format: :html)
    described_class.new(HudApr::Fy2020::AprClient.where(id: record.id), record.report_instance, user, question: 'Question 7', format: format)
  end

  def display_members(record, format:)
    user.policy_context.preload_client_dependencies(
      [record.destination_client_id_for_pii] + described_class.household_member_client_ids([record]),
    )
    presenter_for(record, format: format).display_value(record, 'household_members')
  end

  def allow_download_pii(allowed)
    GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: allowed)
    GrdaWarehouse::Config.invalidate_cache
  end

  [:acl, :legacy].each do |mode|
    context "for a #{mode} user" do
      let(:user) { mode == :acl ? create(:acl_user) : create(:user) }
      let(:members) do
        [
          member_hash(first_member_client, first_member_dob, age: 45),
          member_hash(second_member_client, second_member_dob, age: 15),
        ]
      end

      before { allow_download_pii(true) }

      context 'when the role on the project can not view DOBs' do
        before { grant_project_access(user, without_dob_role, [project], mode: mode) }

        it 'redacts the members\' DOBs and keeps their other values' do
          record = build_record(members)

          [:html, :xlsx].each do |format|
            output = presenter_for(record, format: format).display_value(record, 'household_members')

            expect(output).not_to include(first_member_dob)
            expect(output).not_to include(second_member_dob)
            expect(output.scan('Redacted').size).to eq(2)
            expect(CGI.unescapeHTML(output)).to include('"age" => 45').and include('"age" => 15')
          end
        end

        it 'leaves the stored household members unchanged' do
          record = build_record(members)

          presenter_for(record).display_value(record, 'household_members')

          expect(record.household_members.map { |member| member['dob'] }).to eq([first_member_dob, second_member_dob])
          expect(record.reload.household_members.map { |member| member['dob'] }).to eq([first_member_dob, second_member_dob])
        end
      end

      context 'when the role on the project can view DOBs' do
        before { grant_project_access(user, with_dob_role, [project], mode: mode) }

        it 'shows the members\' DOBs' do
          record = build_record(members)

          [:html, :xlsx].each do |format|
            output = presenter_for(record, format: format).display_value(record, 'household_members')

            expect(output).to include(first_member_dob).and include(second_member_dob)
            expect(output).not_to include('Redacted')
          end
        end

        it 'shows no DOB in the export when downloads exclude PII' do
          allow_download_pii(false)
          record = build_record(members)

          output = presenter_for(record, format: :xlsx).display_value(record, 'household_members')

          expect(output).not_to include(first_member_dob)
          expect(output).not_to include(second_member_dob)
        end
      end
    end
  end

  context 'with a member restricted in HMIS' do
    let(:user) { create(:acl_user) }
    let!(:hmis_ds) { create(:hmis_primary_data_source) }
    let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
    let!(:restricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Restricted', last_name: 'Client') }
    let(:unrestricted_member) { member_hash(second_member_client, second_member_dob, age: 15, source_client_id: unlinked_client_id) }

    before do
      allow_download_pii(true)
      grant_project_access(user, create(:role, can_view_projects: true, can_view_full_dob: true), [project], mode: :acl)
      GrdaWarehouse::WarehouseClient.create!(
        destination_id: first_member_client.id,
        source_id: restricted_source_client.id,
        data_source_id: hmis_ds.id,
        id_in_source: restricted_source_client.id.to_s,
      )
      restricted_source_client.mark_as_restricted!(user: hmis_user)
    end

    def expect_only_first_member_redacted(record)
      [:html, :xlsx].each do |format|
        output = display_members(record, format: format)

        expect(output).not_to include(first_member_dob)
        expect(output).to include(second_member_dob)
        expect(output.scan('Redacted').size).to eq(1)
      end
    end

    it 'redacts only the restricted member\'s DOB' do
      record = build_record([member_hash(first_member_client, first_member_dob, age: 45), unrestricted_member])

      expect_only_first_member_redacted(record)
    end

    it 'redacts a restricted member stored with only a source client id' do
      record = build_record([{ 'source_client_id' => restricted_source_client.id, 'dob' => first_member_dob, 'age' => 45 }, unrestricted_member])

      expect_only_first_member_redacted(record)
      all_fields_presenter = described_class.new(HudApr::Fy2020::AprClient.where(id: record.id), record.report_instance, user)
      expect(all_fields_presenter.display_value(record, 'dob')).to eq(hoh_dob)
    end

    it 'redacts a member whose restriction is only reachable from the stored source id' do
      merged_away = create(:grda_warehouse_hud_client)
      record = build_record(
        [member_hash(merged_away, first_member_dob, age: 45, source_client_id: restricted_source_client.id), unrestricted_member],
      )

      expect_only_first_member_redacted(record)
    end

    it 'redacts a member with no client id when the row\'s client is restricted' do
      hoh_source = create(:hmis_hud_client, data_source: hmis_ds)
      GrdaWarehouse::WarehouseClient.create!(
        destination_id: hoh_client.id,
        source_id: hoh_source.id,
        data_source_id: hmis_ds.id,
        id_in_source: hoh_source.id.to_s,
      )
      hoh_source.mark_as_restricted!(user: hmis_user)
      record = build_record([{ 'dob' => first_member_dob, 'age' => 45 }, unrestricted_member])

      expect_only_first_member_redacted(record)
    end
  end

  context 'with a member restricted only on the stored destination id' do
    let(:user) { create(:acl_user) }
    let(:source_data_source) { create(:grda_warehouse_data_source) }
    let(:restricted_destination) { create(:grda_warehouse_hud_client) }
    let(:source_client) { create(:grda_warehouse_hud_client, data_source: source_data_source) }

    before do
      allow_download_pii(true)
      grant_project_access(user, create(:role, can_view_projects: true, can_view_full_dob: true), [project], mode: :acl)
      link = GrdaWarehouse::WarehouseClient.create!(
        destination_id: restricted_destination.id,
        source_id: source_client.id,
        data_source_id: source_data_source.id,
        id_in_source: source_client.id.to_s,
      )
      DestinationClientRestriction.new(restricted_destination).restrict!(user: user)
      link.update!(deleted_at: Time.current)
    end

    it 'redacts a member whose restriction is only on the stored destination id' do
      record = build_record(
        [
          member_hash(restricted_destination, first_member_dob, age: 45, source_client_id: source_client.id),
          member_hash(second_member_client, second_member_dob, age: 15, source_client_id: unlinked_client_id),
        ],
      )

      [:html, :xlsx].each do |format|
        output = display_members(record, format: format)

        expect(output).not_to include(first_member_dob)
        expect(output).to include(second_member_dob)
        expect(output.scan('Redacted').size).to eq(1)
      end
    end
  end
end
