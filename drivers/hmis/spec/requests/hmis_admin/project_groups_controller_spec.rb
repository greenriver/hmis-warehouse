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

        patch hmis_admin_project_group_path(group), params: { filters: { name: 'Renamed', slug: 'mar', data_source_id: other_ds.id } }

        expect(response).to redirect_to(hmis_admin_project_group_path(group))
        expect(Hmis::ProjectGroup.find(group.id)).to have_attributes(name: 'Renamed', data_source_id: data_source.id)
      end

      context 'when the group has a project' do
        let!(:p1) { create(:hmis_hud_project, data_source: data_source) }
        let!(:p2) { create(:hmis_hud_project, data_source: data_source) }
        let!(:group) { create(:hmis_project_group, data_source: data_source, name: 'Original', slug: 'mar', with_projects: [p1]) }
        let(:params) do
          {
            filters: {
              name: 'Renamed',
              slug: 'mar',
              inclusion_criteria: { project_ids: ['', p1.id.to_s, p2.id.to_s] },
              exclusion_criteria: { project_ids: ['', p1.id.to_s] },
            },
          }
        end

        it 'saves the criteria and refreshes the project list' do
          expect(group.projects).to contain_exactly(p1)

          patch hmis_admin_project_group_path(group), params: params

          expect(response).to redirect_to(hmis_admin_project_group_path(group))
          expect(Hmis::ProjectGroup.find(group.id).projects).to contain_exactly(p2)
        end

        it 'saves nothing when refreshing the project list fails' do
          allow_any_instance_of(Hmis::ProjectGroup).to receive(:maintain_projects!).and_raise(ActiveRecord::StatementInvalid, 'refresh failed')

          expect { patch hmis_admin_project_group_path(group), params: params }.to raise_error(ActiveRecord::StatementInvalid, 'refresh failed')

          stored = Hmis::ProjectGroup.find(group.id)
          expect(stored.name).to eq('Original')
          expect(stored.parsed_inclusion_criteria.project_ids).to eq([p1.id.to_s])
        end
      end

      it 're-renders with an error and keeps the stored name when another group has the name' do
        create(:hmis_project_group, data_source: data_source, name: 'Taken')
        original_name = group.name

        patch hmis_admin_project_group_path(group), params: { filters: { name: 'Taken', slug: 'mar' } }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Name has already been taken')
        expect(Hmis::ProjectGroup.find(group.id).name).to eq(original_name)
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
        expect(response.body).to include("cannot be changed while used by form rules: #{form.identifier}")
        expect(Hmis::ProjectGroup.find(group.id).slug).to eq('mar')
      end
    end

    describe 'POST create' do
      it 'creates an empty group in the submitted data source' do
        expect do
          post hmis_admin_project_groups_path, params: { filters: { name: 'New Group', data_source_id: data_source.id } }
        end.to change(Hmis::ProjectGroup, :count).by(1)

        created = Hmis::ProjectGroup.find_by!(name: 'New Group')
        expect(response).to redirect_to(hmis_admin_project_group_path(created))
        expect(created.data_source_id).to eq(data_source.id)
        expect(created.projects).to be_empty
      end

      it 're-renders with an error that does not carry to the next page when another group has the name' do
        expect do
          post hmis_admin_project_groups_path, params: { filters: { name: group.name, data_source_id: data_source.id } }
        end.not_to change(Hmis::ProjectGroup, :count)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Name has already been taken')

        get hmis_admin_project_groups_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('has already been taken')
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
        expect(response.body).to include("Form item rules: #{form.identifier}")
      end

      it 'disables delete and counts the active form rules that target the group' do
        form = create(:hmis_form_definition, data_source: data_source)
        create(:hmis_form_instance, definition: form, entity: group, data_source: data_source, active: true)
        create(:hmis_form_instance, definition: form, entity: group, data_source: data_source, active: false)

        get edit_hmis_admin_project_group_path(group)

        expect(response).to have_http_status(:ok)
        expect(group_delete_links).to be_empty
        expect(response.body).to include('Active form rules (1)')
      end
    end

    describe 'GET show' do
      it 'lists the forms whose active rules target the group' do
        active_form = create(:hmis_form_definition, data_source: data_source, title: 'Active Rule Form')
        inactive_form = create(:hmis_form_definition, data_source: data_source, title: 'Inactive Rule Form')
        create(:hmis_form_instance, definition: active_form, entity: group, data_source: data_source, active: true)
        create(:hmis_form_instance, definition: inactive_form, entity: group, data_source: data_source, active: false)

        get hmis_admin_project_group_path(group)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Related Form Rules (1)', 'Active Rule Form')
        expect(response.body).not_to include('Inactive Rule Form')
      end
    end

    describe 'DELETE destroy' do
      let!(:collection) { create(:hmis_access_group, with_entities: [group]) }
      let(:entity_scope) { Hmis::GroupViewableEntity.where(entity_type: Hmis::ProjectGroup.sti_name, entity_id: group.id) }

      it 'deletes an unreferenced group and its viewable-entity rows' do
        expect { delete hmis_admin_project_group_path(group) }.to change(entity_scope, :count).from(1).to(0)

        expect(response).to redirect_to(hmis_admin_project_groups_path)
        expect(Hmis::ProjectGroup.exists?(group.id)).to be false
      end

      it 'keeps the group and its viewable-entity rows, and shows the error, when a form references it' do
        form = create(:hmis_form_definition, data_source: data_source, definition: { 'item' => [{ 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => rule }] })
        expect(entity_scope.count).to eq(1)

        delete hmis_admin_project_group_path(group)

        expect(response).to redirect_to(hmis_admin_project_group_path(group))
        expect(flash[:error]).to include(form.identifier)
        expect(Hmis::ProjectGroup.exists?(group.id)).to be true
        expect(entity_scope.count).to eq(1)
      end

      it 'keeps the group and its viewable-entity rows, and shows the error, when a workspace uses it' do
        create(:hmis_workspace, data_source: data_source, project_group: group)

        delete hmis_admin_project_group_path(group)

        expect(response).to redirect_to(hmis_admin_project_group_path(group))
        expect(flash[:error]).to eq('Cannot delete record because dependent workspaces exist')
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

    it 'denies GET index' do
      get hmis_admin_project_groups_path

      expect(response).to have_http_status(:redirect)
      expect(response.body).not_to include(group.name)
    end

    it 'denies POST create and adds no group' do
      expect do
        post hmis_admin_project_groups_path, params: { filters: { name: 'New Group', data_source_id: data_source.id } }
      end.not_to change(Hmis::ProjectGroup, :count)

      expect(response).to have_http_status(:redirect)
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
