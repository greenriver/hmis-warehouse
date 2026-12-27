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

  it 'does not create a group with a blank name' do
    expect do
      post hmis_admin_project_groups_path, params: { filters: { name: ' ', data_source_id: data_source.id } }
    end.not_to change(Hmis::ProjectGroup, :count)

    expect(Nokogiri::HTML(response.body).text).to include("Name can't be blank")
  end

  it 'does not save a blank name or the other changes submitted with it' do
    patch hmis_admin_project_group_path(project_group),
          params: { filters: { name: '', inclusion_criteria: { project_ids: [added_project.id.to_s] }, exclusion_criteria: { project_ids: [''] } } }

    expect(Nokogiri::HTML(response.body).text).to include("Name can't be blank")
    saved_group = Hmis::ProjectGroup.find(project_group.id)
    expect(saved_group.name).to eq(project_group.name)
    expect(saved_group.parsed_inclusion_criteria.project_ids.map(&:to_i)).to contain_exactly(kept_project.id, removed_project.id)
    expect(saved_group.projects).to contain_exactly(kept_project, removed_project)
  end

  it 'does not save a name already used in the data source or the other changes submitted with it' do
    create(:hmis_project_group, data_source: data_source, name: 'Taken Name')

    patch hmis_admin_project_group_path(project_group),
          params: { filters: { name: 'Taken Name', inclusion_criteria: { project_ids: [added_project.id.to_s] }, exclusion_criteria: { project_ids: [''] } } }

    expect(Nokogiri::HTML(response.body).text).to include('Name has already been taken')
    saved_group = Hmis::ProjectGroup.find(project_group.id)
    expect(saved_group.name).to eq(project_group.name)
    expect(saved_group.parsed_inclusion_criteria.project_ids.map(&:to_i)).to contain_exactly(kept_project.id, removed_project.id)
  end

  it 'shows a create error only on the form it belongs to' do
    post hmis_admin_project_groups_path, params: { filters: { name: ' ', data_source_id: data_source.id } }
    expect(Nokogiri::HTML(response.body).text).to include("Name can't be blank")

    get hmis_admin_project_groups_path

    expect(Nokogiri::HTML(response.body).text).to include(project_group.name)
    expect(Nokogiri::HTML(response.body).text).not_to include("Name can't be blank")
  end

  it 'shows an update error only on the form it belongs to' do
    patch hmis_admin_project_group_path(project_group),
          params: { filters: { name: '', inclusion_criteria: { project_ids: [''] }, exclusion_criteria: { project_ids: [''] } } }
    expect(Nokogiri::HTML(response.body).text).to include("Name can't be blank")

    get hmis_admin_project_groups_path

    expect(Nokogiri::HTML(response.body).text).to include(project_group.name)
    expect(Nokogiri::HTML(response.body).text).not_to include("Name can't be blank")
  end

  it 'creates a group with the name of a deleted group' do
    create(:hmis_project_group, data_source: data_source, name: 'Deleted Name').destroy!

    post hmis_admin_project_groups_path, params: { filters: { name: 'Deleted Name', data_source_id: data_source.id } }

    group = Hmis::ProjectGroup.find_by!(name: 'Deleted Name')
    expect(response).to redirect_to(hmis_admin_project_group_path(group))
  end

  it 'does not save new criteria when rebuilding the project list fails' do
    allow(Hmis::Hud::Project).to receive(:hmis).and_raise(ArgumentError, 'rebuild failed')

    expect do
      patch hmis_admin_project_group_path(project_group),
            params: { filters: { name: 'New Name', inclusion_criteria: { project_ids: [added_project.id.to_s] }, exclusion_criteria: { project_ids: [''] } } }
    end.to raise_error(ArgumentError, 'rebuild failed')

    saved_group = Hmis::ProjectGroup.find_by!(id: project_group.id)
    expect(saved_group.name).not_to eq('New Name')
    expect(saved_group.parsed_inclusion_criteria.project_ids.map(&:to_i)).to contain_exactly(kept_project.id, removed_project.id)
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
