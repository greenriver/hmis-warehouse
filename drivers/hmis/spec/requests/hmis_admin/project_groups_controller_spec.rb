###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisAdmin::ProjectGroupsController, type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:admin) { create(:acl_user) }
  let!(:organization) { create(:hmis_hud_organization, data_source: data_source) }
  let!(:kept_project) { create(:hmis_hud_project, data_source: data_source, organization: organization) }
  let!(:removed_project) { create(:hmis_hud_project, data_source: data_source, organization: organization) }
  let!(:added_project) { create(:hmis_hud_project, data_source: data_source, organization: organization) }
  let!(:project_group) { create(:hmis_project_group, data_source: data_source, with_projects: [kept_project, removed_project]) }

  before do
    create_access_control(Hmis::User.find(admin.id), data_source)
    sign_in admin
  end

  it 'records which projects a save added or removed, and the user' do
    PaperTrailHelper.with_paper_trail do
      patch hmis_admin_project_group_path(project_group),
            params: { filters: { name: project_group.name, inclusion_criteria: { project_ids: [kept_project.id.to_s, added_project.id.to_s] }, exclusion_criteria: { project_ids: [''] } } }
    end

    version = project_group.versions.reload.find { |v| v.changeset.key?('member_project_ids') }
    expect(version.changeset['member_project_ids']).to eq(
      [[kept_project.id, removed_project.id].sort, [kept_project.id, added_project.id].sort],
    )
    expect(version).to have_attributes(whodunnit: admin.id.to_s, user_id: admin.id)
  end
end
