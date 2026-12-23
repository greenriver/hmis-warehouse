###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HudPathReport::Fy2020::PathClient, type: :model do
  let(:pii_policy) { instance_double('PiiPolicy') }

  def rendered(client, column)
    page = Capybara.string(client.display_value(column, pii_policy: pii_policy))
    {
      headers: page.all('th').map(&:text),
      rows: page.all('tr').map { |tr| tr.all('td').map(&:text) }.reject(&:empty?),
    }
  end

  it 'lists each service on its own row with its date and HUD label' do
    client = described_class.new(services: { '2025-12-01' => [4, 6], '2025-11-15' => [1] })

    expect(rendered(client, 'services')).to eq(
      headers: ['Date', 'Service'],
      rows: [
        ['2025-11-15', HudHelper.util.path_services(1)],
        ['2025-12-01', HudHelper.util.path_services(4)],
        ['2025-12-01', HudHelper.util.path_services(6)],
      ],
    )
  end

  it 'lists each referral on its own row with its date, HUD label, and outcome' do
    client = described_class.new(referrals: { '2026-01-20' => [[3, 2]], '2025-12-01' => [[1, 1], [8, nil]] })

    expect(rendered(client, 'referrals')).to eq(
      headers: ['Date', 'Referral', 'Outcome'],
      rows: [
        ['2025-12-01', HudHelper.util.path_referral(1), 'Attained'],
        ['2025-12-01', HudHelper.util.path_referral(8), ''],
        ['2026-01-20', HudHelper.util.path_referral(3), 'Not attained'],
      ],
    )
  end

  it 'orders "Jan 29, 2025" style service and referral dates by date and shows them as ISO dates' do
    client = described_class.new(
      services: { 'Dec 1, 2025' => [4], 'Nov 15, 2025' => [1] },
      referrals: { 'Jan 20, 2026' => [[3, 2]], 'Nov 15, 2025' => [[1, 1]] },
    )

    expect(rendered(client, 'services')[:rows]).to eq(
      [
        ['2025-11-15', HudHelper.util.path_services(1)],
        ['2025-12-01', HudHelper.util.path_services(4)],
      ],
    )
    expect(rendered(client, 'referrals')[:rows]).to eq(
      [
        ['2025-11-15', HudHelper.util.path_referral(1), 'Attained'],
        ['2026-01-20', HudHelper.util.path_referral(3), 'Not attained'],
      ],
    )
  end

  it 'labels income fields with their HUD names and translates yes/no responses' do
    client = described_class.new(incomes_at_entry: { 'SSI' => 0, 'Earned' => 1, 'EarnedAmount' => '450.0', 'SNAP' => 99 })
    page = Capybara.string(client.display_value('incomes_at_entry', pii_policy: pii_policy))
    fields = page.all('tr').to_h { |tr| [tr.find('th').text, tr.find('td').text] }

    expect(fields).to eq(
      'Earned income' => 'Yes',
      'Earned income amount' => '450.0',
      'Supplemental Security Income (SSI)' => 'No',
      'Supplemental Nutrition Assistance Program (SNAP)' => 'Data not collected',
    )
  end

  it 'renders nothing for a client with no services' do
    expect(described_class.new(services: {}).display_value('services', pii_policy: pii_policy)).to eq('')
  end

  it 'describes income columns with HUD labels and leaves other columns undescribed' do
    expect(described_class.structured_value_spec('incomes_at_exit').labels['SSI']).to eq('Supplemental Security Income (SSI)')
    expect(described_class.structured_value_spec('services')).to eq(StructuredData::ColumnSpec::NONE)
  end
end
