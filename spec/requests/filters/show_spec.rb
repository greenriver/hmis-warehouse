###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Filter selection summary', type: :request do
  let(:project_placeholder) { GrdaWarehouse::Hud::Project.confidential_project_name }
  let(:organization_placeholder) { GrdaWarehouse::Hud::Organization.confidential_organization_name }
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:open_organization) { create_organization('Open Agency') }
  let!(:secret_organization) { create_organization('Secret Agency', confidential: true) }
  let!(:open_project) { create_project('Open Shelter', open_organization) }
  let!(:secret_project) { create_project('Secret Shelter', open_organization, confidential: true) }
  let!(:project_in_secret_organization) { create_project('Unflagged Shelter', secret_organization) }

  # Reporting on confidential projects doesn't include seeing their names
  let(:report_permissions) { { can_view_projects: true, can_view_assigned_reports: true, can_report_on_confidential_projects: true } }

  def create_organization(name, **attributes)
    create(:hud_organization, data_source: data_source, OrganizationName: name, **attributes)
  end

  def create_project(name, organization, **attributes)
    create(:hud_project, data_source: data_source, OrganizationID: organization.OrganizationID, ProjectName: name, ProjectType: 1, **attributes)
  end

  def create_viewer(**permissions)
    create(:acl_user).tap do |user|
      collection = create(:collection)
      collection.set_viewables(data_sources: [data_source.id])
      setup_access_control(user, create(:role, **permissions), collection)
    end
  end

  def listed_names(**selections)
    post filter_path, params: { filter: selections.transform_values { |ids| ids.map(&:to_s) }, selected_keys: selections.keys }
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css('.report-parameters__parameter .parameter-value').text.split(/, and |, | and /)
  end

  [:project_ids, :excluded_project_ids, :secondary_project_ids].each do |key|
    describe key.to_s do
      let(:selection) { { key => [open_project, secret_project, project_in_secret_organization].map(&:id) } }

      it 'masks confidential projects for a user who cannot view their names' do
        sign_in create_viewer(**report_permissions)

        expect(listed_names(**selection)).to contain_exactly('Open Shelter', project_placeholder, project_placeholder)
      end

      it 'names confidential projects for a user who can view their names' do
        sign_in create_viewer(**report_permissions, can_view_confidential_project_names: true)

        expect(listed_names(**selection)).to contain_exactly('Open Shelter', 'Secret Shelter', 'Unflagged Shelter')
      end
    end
  end

  describe 'organization_ids' do
    let(:selection) { { organization_ids: [open_organization.id, secret_organization.id] } }

    it 'masks confidential organizations for a user who cannot view their names' do
      sign_in create_viewer(**report_permissions)

      expect(listed_names(**selection)).to contain_exactly('Open Agency', organization_placeholder)
    end

    it 'names confidential organizations for a user who can view their names' do
      sign_in create_viewer(**report_permissions, can_view_confidential_project_names: true)

      expect(listed_names(**selection)).to contain_exactly('Open Agency', 'Secret Agency')
    end
  end
end
