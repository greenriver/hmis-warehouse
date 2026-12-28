###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class Admin::FormRuleInput < Types::BaseInputObject
    argument :project_type, Types::HmisSchema::Enums::ProjectType, required: false
    argument :funder, Types::HmisSchema::Enums::Hud::FundingSource, required: false
    argument :other_funder, String, required: false
    argument :organization_id, ID, required: false
    argument :project_id, ID, required: false
    argument :project_group_id, ID, required: false
    argument :data_collected_about, Types::Forms::Enums::DataCollectedAbout, required: false
    argument :service_type_id, ID, required: false
    argument :service_category_id, ID, required: false

    def to_attributes
      attrs = {
        project_type: project_type,
        funder: funder,
        other_funder: other_funder,
        data_collected_about: data_collected_about,
        custom_service_type_id: service_type_id,
        custom_service_category_id: service_category_id,
        active: true,
      }
      attrs[:entity] = if project_id.present?
        Hmis::Hud::Project.viewable_by(current_user).find(project_id)
      elsif organization_id.present?
        Hmis::Hud::Organization.viewable_by(current_user).find(organization_id)
      elsif project_group_id.present?
        Hmis::ProjectGroup.where(data_source_id: current_user.hmis_data_source_id).find(project_group_id)
      end
      attrs
    end
  end
end
