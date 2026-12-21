###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisAdmin::ProjectGroupsController, type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:admin_user) { create(:acl_user) }
  let!(:group) { create(:hmis_project_group, data_source: data_source, slug: 'mar') }
  let(:rule) { { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => 'mar' } }

  def update_params(slug)
    { filters: { name: group.name, slug: slug } }
  end

  context 'as an HMIS admin' do
    before do
      create_access_control(Hmis::User.find(admin_user.id), [])
      sign_in admin_user
    end

    describe 'PATCH update' do
      it 'saves a valid slug' do
        patch hmis_admin_project_group_path(group), params: update_params('mar-2026')

        expect(response).to redirect_to(hmis_admin_project_group_path(group))
        expect(Hmis::ProjectGroup.find(group.id).slug).to eq('mar-2026')
      end

      it 'ignores a submitted data_source_id' do
        other_ds = create(:hmis_data_source)

        patch hmis_admin_project_group_path(group), params: { filters: { name: group.name, slug: 'mar', data_source_id: other_ds.id } }

        expect(Hmis::ProjectGroup.find(group.id).data_source_id).to eq(data_source.id)
      end

      it 'records the slug change in the audit trail with the admin as whodunnit' do
        PaperTrailHelper.with_paper_trail do
          patch hmis_admin_project_group_path(group), params: update_params('mar-2026')
        end

        version = Hmis::ProjectGroup.find(group.id).versions.last
        expect(version.changeset['slug']).to eq(['mar', 'mar-2026'])
        expect(version.whodunnit).to eq(admin_user.id.to_s)
      end

      it 're-renders with the format error and keeps the stored slug when the slug is invalid' do
        patch hmis_admin_project_group_path(group), params: update_params('Not Valid')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('is invalid')
        expect(Hmis::ProjectGroup.find(group.id).slug).to eq('mar')
      end

      it 'does not repeat the error on the next page load' do
        patch hmis_admin_project_group_path(group), params: update_params('Not Valid')
        expect(response.body).to include('is invalid')

        get hmis_admin_project_group_path(group)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('is invalid')
      end

      it 're-renders with the form name and keeps the slug when a published form references it' do
        form = create(:hmis_form_definition, data_source: data_source, definition: { 'item' => [{ 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => rule }] })

        patch hmis_admin_project_group_path(group), params: update_params('mar-2026')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(form.identifier)
        expect(Hmis::ProjectGroup.find(group.id).slug).to eq('mar')
      end
    end

    describe 'GET edit' do
      def group_delete_links
        Nokogiri::HTML(response.body).css("a[data-method='delete'][href='#{hmis_admin_project_group_path(group)}']")
      end

      it 'shows an enabled delete link for an unreferenced group' do
        get edit_hmis_admin_project_group_path(group)

        expect(response).to have_http_status(:ok)
        expect(group_delete_links.size).to eq(1)
      end

      it 'disables delete and names the form when a form references the slug' do
        form = create(:hmis_form_definition, data_source: data_source, definition: { 'item' => [{ 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => rule }] })

        get edit_hmis_admin_project_group_path(group)

        expect(response).to have_http_status(:ok)
        expect(group_delete_links).to be_empty
        expect(response.body).to include("Form rules: #{form.identifier}")
      end
    end

    describe 'DELETE destroy' do
      let!(:collection) { create(:hmis_access_group, with_entities: [group]) }

      it 'deletes an unreferenced group' do
        delete hmis_admin_project_group_path(group)

        expect(response).to redirect_to(hmis_admin_project_groups_path)
        expect(Hmis::ProjectGroup.exists?(group.id)).to be false
      end

      it 'keeps the group and its viewable-entity rows, and shows the error, when a form references it' do
        form = create(:hmis_form_definition, data_source: data_source, definition: { 'item' => [{ 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => rule }] })
        entity_scope = Hmis::GroupViewableEntity.where(entity_type: Hmis::ProjectGroup.sti_name, entity_id: group.id)
        expect(entity_scope.count).to eq(1)

        delete hmis_admin_project_group_path(group)

        expect(response).to redirect_to(hmis_admin_project_group_path(group))
        expect(flash[:error]).to include(form.identifier)
        expect(Hmis::ProjectGroup.exists?(group.id)).to be true
        expect(entity_scope.count).to eq(1)
      end
    end
  end

  context 'as a user without HMIS admin access' do
    let!(:non_admin) { create(:acl_user) }

    before do
      create_access_control(Hmis::User.find(non_admin.id), data_source, without_permission: [:can_administer_hmis])
      sign_in non_admin
    end

    it 'denies PATCH update and leaves the slug unchanged' do
      patch hmis_admin_project_group_path(group), params: update_params('hijacked')

      expect(response).to have_http_status(:redirect)
      expect(response.location).not_to include(hmis_admin_project_group_path(group))
      expect(Hmis::ProjectGroup.find(group.id).slug).to eq('mar')
    end

    it 'denies DELETE destroy and leaves the group in place' do
      delete hmis_admin_project_group_path(group)

      expect(response).to have_http_status(:redirect)
      expect(response.location).not_to include(hmis_admin_project_groups_path)
      expect(Hmis::ProjectGroup.exists?(group.id)).to be true
    end
  end
end
