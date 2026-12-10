###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# The class is defined in the rake file, which Zeitwerk doesn't autoload. Load it once here;
# re-loading per example would redefine its constants.
load Rails.root.join('drivers/hmis/lib/tasks/one_time_az_pls_wip_link_ids_20261210.rake')

RSpec.describe OneTimeAzPlsWipLinkIds20261210 do
  let!(:data_source) { create(:hmis_data_source) }
  let(:original_values) do
    {
      'primaryreasonforhomle' => 'New to Area',
      'locationofpriorreside' => 'Maricopa County',
      'hud_zipcodelastpermaddr' => '85001',
      'other_question' => 'unchanged',
    }
  end

  def wip_intake(values)
    create(:hmis_wip_custom_assessment, data_source: data_source, values: values, DataCollectionStage: 1)
  end

  def run!(dry_run: false)
    described_class.new(dry_run: dry_run).run!
  end

  it 'copies each answer to the _a link ID and keeps the original' do
    assessment = wip_intake(original_values)

    summary = run!

    expect(summary.updated_assessment_ids).to eq([assessment.id])
    expect(assessment.form_processor.reload.values).to eq(
      original_values.merge(
        'primaryreasonforhomle_a' => 'New to Area',
        'locationofpriorreside_a' => 'Maricopa County',
        'hud_zipcodelastpermaddr_a' => '85001',
      ),
    )
  end

  it 'copies only the questions that have a saved key' do
    assessment = wip_intake({ 'locationofpriorreside' => 'Pima County' })

    run!

    expect(assessment.form_processor.reload.values).to eq(
      'locationofpriorreside' => 'Pima County',
      'locationofpriorreside_a' => 'Pima County',
    )
  end

  it 'leaves an existing _a answer alone' do
    assessment = wip_intake({ 'primaryreasonforhomle' => 'New to Area', 'primaryreasonforhomle_a' => 'Medical Problems' })

    summary = run!

    expect(summary.updated_assessment_ids).to be_empty
    expect(assessment.form_processor.reload.values['primaryreasonforhomle_a']).to eq('Medical Problems')
  end

  it 'is a no-op when run again' do
    wip_intake(original_values)
    run!

    expect(run!.updated_assessment_ids).to be_empty
  end

  it 'skips submitted Intakes and in-progress assessments of other roles' do
    submitted = create(:hmis_custom_assessment, data_source: data_source, values: original_values, DataCollectionStage: 1)
    wip_exit = create(:hmis_wip_custom_assessment, data_source: data_source, values: original_values, DataCollectionStage: 3)

    summary = run!

    expect(summary.updated_assessment_ids).to be_empty
    expect(submitted.form_processor.reload.values).to eq(original_values)
    expect(wip_exit.form_processor.reload.values).to eq(original_values)
  end

  it 'changes nothing in a dry run' do
    assessment = wip_intake(original_values)

    summary = run!(dry_run: true)

    expect(summary.updated_assessment_ids).to eq([assessment.id])
    expect(assessment.form_processor.reload.values).to eq(original_values)
  end
end
