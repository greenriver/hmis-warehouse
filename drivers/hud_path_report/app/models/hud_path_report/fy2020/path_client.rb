###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HudPathReport::Fy2020
  class PathClient < ::HudReports::ReportClientBase
    self.table_name = 'hud_report_path_clients'

    include HasPiiAttributes
    pii_attr :first_name
    pii_attr :last_name
    pii_attr :dob
    pii_attr :age

    has_many :hud_reports_universe_members, inverse_of: :universe_membership, class_name: 'HudReports::UniverseMember', foreign_key: :universe_membership_id
    belongs_to :client, class_name: 'GrdaWarehouse::Hud::Client', optional: true
    belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource', optional: true

    def self.detail_headers
      special = ['destination_client_id', 'client_id', 'personal_id', 'first_name', 'last_name']
      remove = ['id', 'created_at', 'updated_at']
      cols = special + (column_names - special - remove)
      cols.map do |h|
        label = case h
        when 'client_id'
          'Warehouse Source Client ID'
        when 'destination_client_id'
          'Warehouse Client ID'
        when 'personal_id'
          'HMIS Personal ID'
        else
          h.humanize
        end
        [h, label]
      end.to_h
    end

    INCOME_COLUMNS = ['incomes_at_entry', 'incomes_at_exit', 'incomes_at_report_end'].freeze

    # HUD Data Standards names for the IncomeBenefits fields the income columns hold
    INCOME_SOURCE_LABELS = {
      'Earned' => 'Earned income',
      'Unemployment' => 'Unemployment insurance',
      'SSI' => 'Supplemental Security Income (SSI)',
      'SSDI' => 'Social Security Disability Insurance (SSDI)',
      'VADisabilityService' => 'VA service-connected disability compensation',
      'VADisabilityNonService' => 'VA non-service-connected disability pension',
      'PrivateDisability' => 'Private disability insurance',
      'WorkersComp' => "Worker's compensation",
      'TANF' => 'Temporary Assistance for Needy Families (TANF)',
      'GA' => 'General assistance (GA)',
      'SocSecRetirement' => 'Retirement income from Social Security',
      'Pension' => 'Pension or retirement income from a former job',
      'ChildSupport' => 'Child support',
      'Alimony' => 'Alimony and other spousal support',
      'OtherIncomeSource' => 'Other income source',
    }.freeze
    INCOME_AMOUNT_LABELS = GrdaWarehouse::Hud::IncomeBenefit::SOURCES.to_h do |source, amount|
      [amount.to_s, "#{INCOME_SOURCE_LABELS.fetch(source.to_s)} amount"]
    end.freeze
    BENEFIT_AND_INSURANCE_LABELS = {
      'SNAP' => 'Supplemental Nutrition Assistance Program (SNAP)',
      'WIC' => 'Special Supplemental Nutrition Program for Women, Infants, and Children (WIC)',
      'TANFChildCare' => 'TANF child care services',
      'TANFTransportation' => 'TANF transportation services',
      'OtherTANF' => 'Other TANF-funded services',
      'OtherBenefitsSource' => 'Other benefit source',
      'Medicaid' => 'Medicaid',
      'Medicare' => 'Medicare',
      'SCHIP' => "State Children's Health Insurance Program",
      'VHAServices' => 'Veterans Health Administration (VHA) medical services',
      'EmployerProvided' => 'Employer-provided health insurance',
      'COBRA' => 'Health insurance obtained through COBRA',
      'PrivatePay' => 'Private pay health insurance',
      'StateHealthIns' => 'State health insurance for adults',
      'IndianHealthServices' => 'Indian Health Services program',
      'OtherInsurance' => 'Other health insurance',
    }.freeze
    # Each source is followed by its amount
    INCOME_LABELS = INCOME_SOURCE_LABELS.flat_map do |source, label|
      amount = GrdaWarehouse::Hud::IncomeBenefit::SOURCES.fetch(source.to_sym).to_s
      [[source, label], [amount, INCOME_AMOUNT_LABELS.fetch(amount)]]
    end.to_h.merge(BENEFIT_AND_INSURANCE_LABELS).freeze

    INCOME_SPEC = StructuredData::ColumnSpec.new(labels: INCOME_LABELS)

    def self.structured_value_spec(col)
      col.in?(INCOME_COLUMNS) ? INCOME_SPEC : StructuredData::ColumnSpec::NONE
    end

    private def structured_value(col, value)
      case col
      when 'services' then service_rows(value)
      when 'referrals' then referral_rows(value)
      when *INCOME_COLUMNS then income_responses(value)
      else value
      end
    end

    # Stored as { date => [service type, ...] }. Generators before FY2026 wrote dates as "Jan 29, 2025".
    private def service_rows(services)
      return services unless services.is_a?(Hash)

      services.transform_keys { |date| Date.parse(date) }.sort.flat_map do |date, types|
        Array.wrap(types).map { |type| { 'date' => date.iso8601, 'service' => HudHelper.util.path_services(type) } }
      end
    end

    # Stored as { date => [[referral type, outcome], ...] }
    private def referral_rows(referrals)
      return referrals unless referrals.is_a?(Hash)

      referrals.transform_keys { |date| Date.parse(date) }.sort.flat_map do |date, pairs|
        Array.wrap(pairs).map do |type, outcome|
          {
            'date' => date.iso8601,
            'referral' => HudHelper.util.path_referral(type),
            'outcome' => outcome.nil? ? nil : HudHelper.util.path_referral_outcome(outcome),
          }
        end
      end
    end

    # Source fields hold HUD yes/no responses; amount fields hold dollars
    private def income_responses(incomes)
      return incomes unless incomes.is_a?(Hash)

      incomes.to_h do |key, response|
        next [key, response] if key.in?(INCOME_AMOUNT_LABELS) || response.nil?

        [key, HudHelper.util.no_yes_reasons_for_missing_data(response)]
      end
    end

    def self.detail_headers_for_export
      return detail_headers if GrdaWarehouse::Config.get(:include_pii_in_detail_downloads)

      detail_headers.except('first_name', 'last_name', 'dob', 'ssn')
    end
  end
end
