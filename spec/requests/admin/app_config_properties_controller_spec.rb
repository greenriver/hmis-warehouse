###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::AppConfigPropertiesController, type: :request do
  let!(:user) { create :acl_user }
  let!(:role) { create :admin_role }
  let!(:no_data_source_collection) { create :collection }

  describe 'GET #index' do
    context 'with authorized user' do
      before(:each) do
        setup_access_control(user, role, no_data_source_collection)
        sign_in user
      end

      it 'returns http success' do
        get admin_app_config_properties_path
        expect(response).to have_http_status(:success)
      end

      it 'displays existing app config properties' do
        create(:app_config_property, key: 'test_key', value: { 'foo' => 'bar' })
        get admin_app_config_properties_path
        expect(response.body).to include('test_key')
        expect(response.body).to include('foo')
        expect(response.body).to include('bar')
      end
    end

    context 'with unauthorized user' do
      before(:each) do
        sign_in user
      end

      it 'redirects' do
        get admin_app_config_properties_path
        expect(response).to have_http_status(:redirect)
      end
    end
  end

  describe 'POST #create' do
    before(:each) do
      setup_access_control(user, role, no_data_source_collection)
      sign_in user
    end

    context 'with valid attributes' do
      let(:valid_attrs) { { key: 'new_key', value_input: '{"foo": "bar"}' } }

      it 'creates app config property' do
        expect do
          post admin_app_config_properties_path, params: { app_config_property: valid_attrs }
        end.to change(AppConfigProperty, :count).by(1)
        expect(AppConfigProperty.last.value).to eq({ 'foo' => 'bar' })
      end

      it 'strips whitespace from key' do
        post admin_app_config_properties_path, params: { app_config_property: { key: '  spaced_key  ', value_input: '{"foo": "bar"}' } }
        property = AppConfigProperty.last
        expect(property.key).to eq('spaced_key')
      end

      it 'redirects to index' do
        post admin_app_config_properties_path, params: { app_config_property: valid_attrs }
        expect(response).to redirect_to(admin_app_config_properties_path)
      end
    end

    context 'with invalid attributes' do
      let(:invalid_attrs) { { key: '', value: '' } }

      it 'does not create app config property' do
        expect do
          post admin_app_config_properties_path, params: { app_config_property: invalid_attrs }
        end.not_to change(AppConfigProperty, :count)
      end
    end
  end

  describe 'PATCH #update' do
    let!(:property) { create(:app_config_property) }

    before(:each) do
      setup_access_control(user, role, no_data_source_collection)
      sign_in user
    end

    context 'with valid attributes' do
      let(:valid_attrs) { { value_input: '{"updated": true}' } }

      it 'updates the app config property' do
        patch admin_app_config_property_path(property), params: { app_config_property: valid_attrs }
        property.reload
        expect(property.value).to eq({ 'updated' => true })
      end

      it 'redirects to index' do
        patch admin_app_config_property_path(property), params: { app_config_property: valid_attrs }
        expect(response).to redirect_to(admin_app_config_properties_path)
      end
    end

    context 'with invalid attributes' do
      let(:invalid_attrs) { { key: '' } } # Key is required and disabled in form but let's test controller validation

      it 'does not update the app config property key' do
        original_key = property.key
        patch admin_app_config_property_path(property), params: { app_config_property: invalid_attrs }
        property.reload
        expect(property.key).to eq(original_key)
      end
    end

    context 'with an external ID type that has no label' do
      let(:data_source) { create(:hmis_data_source) }
      let(:stored_types) { [{ 'data_source_id' => data_source.id, 'namespace' => 'legacy_a', 'label' => 'Legacy ID (A)' }] }
      let!(:property) { create(:app_config_property, key: HmisExternalApis::ClientExternalIdConfiguration::KEY, value: stored_types) }

      it 'shows the problem on the form and keeps the stored value' do
        invalid_types = [stored_types.first.except('label')]

        patch admin_app_config_property_path(property), params: { app_config_property: { value_input: invalid_types.to_json } }

        expect(response.body).to include('entry 0 label must be a non-blank string')
        expect(property.reload.value).to eq(stored_types)
      end
    end
  end

  describe 'DELETE #destroy' do
    let!(:property) { create(:app_config_property) }

    before(:each) do
      setup_access_control(user, role, no_data_source_collection)
      sign_in user
    end

    it 'deletes the app config property' do
      expect do
        delete admin_app_config_property_path(property)
      end.to change(AppConfigProperty, :count).by(-1)
    end

    it 'redirects to index' do
      delete admin_app_config_property_path(property)
      expect(response).to redirect_to(admin_app_config_properties_path)
    end
  end

  describe 'change history' do
    let!(:property) { create(:app_config_property) }

    before do
      PaperTrail.enabled = true
      setup_access_control(user, role, no_data_source_collection)
      sign_in user
    end

    after { PaperTrail.enabled = false }

    def latest_version(property_id)
      GrPaperTrail::Version.where(item_type: 'AppConfigProperty', item_id: property_id).order(:id).last
    end

    it 'records the admin and the new value of a created property' do
      post admin_app_config_properties_path, params: { app_config_property: { key: 'new_key', value_input: '{"foo": "bar"}' } }

      version = latest_version(AppConfigProperty.find_by!(key: 'new_key').id)
      expect(version).to have_attributes(event: 'create', whodunnit: user.id.to_s)
      expect(version.changeset).to include('key' => [nil, 'new_key'], 'value' => [nil, { 'foo' => 'bar' }])
    end

    it 'records the admin and the old and new values of an updated property' do
      old_value = property.value

      patch admin_app_config_property_path(property), params: { app_config_property: { value_input: '{"updated": true}' } }

      version = latest_version(property.id)
      expect(version).to have_attributes(event: 'update', whodunnit: user.id.to_s)
      expect(version.changeset['value']).to eq([old_value, { 'updated' => true }])
    end

    it 'records the admin and the old value of a deleted property' do
      delete admin_app_config_property_path(property)

      version = latest_version(property.id)
      expect(version).to have_attributes(event: 'destroy', whodunnit: user.id.to_s)
      expect(version.reify).to have_attributes(key: property.key, value: property.value)
    end
  end
end
