###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

FactoryBot.define do
  factory :external_id_type, class: 'HmisExternalApis::ExternalIdType' do
    association :data_source, factory: :hmis_data_source
    namespace { 'legacy_a' }
    sequence(:label) { |n| "Legacy ID #{n}" }
    sequence(:position)
  end
end
