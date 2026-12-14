###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Hud::DataIntegrity::AnySourceIndicatorFixer, type: :model do
  let!(:hmis_ds) { create :hmis_data_source }
  let(:yesterday) { Date.current - 1.day }

  def create_ib(data_source: hmis_ds, **attrs)
    create(
      :hmis_income_benefit,
      :skip_validate,
      data_source: data_source,
      date_created: yesterday,
      date_updated: yesterday,
      TotalMonthlyIncome: nil,
      **attrs,
    )
  end

  def reloaded(income_benefit)
    Hmis::Hud::IncomeBenefit.find(income_benefit.id)
  end

  def fix!(indicator)
    described_class.for_data_source!(data_source_id: hmis_ds.id, indicator: indicator)
  end

  it 'sets IncomeFromAnySource to 1 when it is 0, 8, 9, 99, or blank and a source is 1' do
    records = [0, 8, 9, 99, nil].map { |value| create_ib(IncomeFromAnySource: value, Earned: 1, EarnedAmount: 50) }
    fix!(:IncomeFromAnySource)
    expect(records.map { |r| reloaded(r).IncomeFromAnySource }).to eq([1, 1, 1, 1, 1])
  end

  it 'checks the last source in each list' do
    income = create_ib(IncomeFromAnySource: 0, WorkersComp: 1, WorkersCompAmount: 50)
    benefits = create_ib(BenefitsFromAnySource: 0, OtherBenefitsSource: 1)
    insurance = create_ib(InsuranceFromAnySource: 0, OtherInsurance: 1)
    described_class::INDICATORS.each_key { |indicator| fix!(indicator) }
    expect([reloaded(income).IncomeFromAnySource, reloaded(benefits).BenefitsFromAnySource, reloaded(insurance).InsuranceFromAnySource]).to eq([1, 1, 1])
  end

  it 'leaves the indicator alone when no source is 1' do
    none = create_ib(IncomeFromAnySource: 0, Earned: 0)
    refused = create_ib(IncomeFromAnySource: 9, Earned: 99)
    cross = create_ib(IncomeFromAnySource: 0, Earned: 0, SNAP: 1, Medicaid: 1)
    fix!(:IncomeFromAnySource)
    expect([reloaded(none).IncomeFromAnySource, reloaded(refused).IncomeFromAnySource, reloaded(cross).IncomeFromAnySource]).to eq([0, 9, 0])
  end

  it 'leaves IncomeFromAnySource alone unless a Yes income source has an amount above zero' do
    no_amount = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: nil)
    zero_amount = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: 0)
    amount_on_no_source = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: nil, SSI: 0, SSIAmount: 20)
    fix!(:IncomeFromAnySource)
    expect([no_amount, zero_amount, amount_on_no_source].map { |r| reloaded(r).IncomeFromAnySource }).to eq([0, 0, 0])
  end

  it 'sets IncomeFromAnySource when any one Yes source has an amount' do
    ib = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: nil, SSI: 1, SSIAmount: 20)
    fix!(:IncomeFromAnySource)
    expect(reloaded(ib).IncomeFromAnySource).to eq(1)
  end

  it 'changes only the named indicator and no source columns' do
    ib = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: 50, BenefitsFromAnySource: 0, SNAP: 1, InsuranceFromAnySource: 0, Medicaid: 1)
    described_class.run!(scope: Hmis::Hud::IncomeBenefit.where(data_source_id: hmis_ds.id), indicator: :IncomeFromAnySource)
    r = reloaded(ib)
    expect([r.IncomeFromAnySource, r.BenefitsFromAnySource, r.InsuranceFromAnySource, r.Earned, r.EarnedAmount.to_i, r.TotalMonthlyIncome]).to eq([1, 0, 0, 1, 50, nil])
    expect(r.DateUpdated).to eq(ib.DateUpdated)
  end

  it 'does not touch records outside the scope' do
    other_ds = create(:hmis_data_source)
    outside = create_ib(data_source: other_ds, IncomeFromAnySource: 0, Earned: 1, EarnedAmount: 50)
    inside = create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: 50)
    fix!(:IncomeFromAnySource)
    expect([reloaded(inside).IncomeFromAnySource, reloaded(outside).IncomeFromAnySource]).to eq([1, 0])
  end

  it 'returns the number of updated records' do
    create_ib(IncomeFromAnySource: 0, Earned: 1, EarnedAmount: 50)
    create_ib(IncomeFromAnySource: 1, Earned: 1, EarnedAmount: 50)
    expect(fix!(:IncomeFromAnySource)).to eq(1)
  end

  it 'rejects an unknown indicator' do
    expect { described_class.run!(scope: Hmis::Hud::IncomeBenefit.all, indicator: :TotalMonthlyIncome) }.to raise_error(ArgumentError)
  end
end
