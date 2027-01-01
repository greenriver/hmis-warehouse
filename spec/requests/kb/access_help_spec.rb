###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The help that replaced the admin Getting Started page
RSpec.describe 'Access controls help', type: :request do
  let(:user) { create(:acl_user) }
  let(:role) { create(:role, can_edit_users: true, can_edit_roles: true, can_edit_collections: true) }
  let(:entry_path) { '/kb/administration/access/warehouse-access-controls' }

  before do
    # Cached for a minute, so another spec's answer could be used
    allow(User).to receive(:anyone_using_acls?).and_return(true)
    setup_access_control(user, role, create(:collection))
    sign_in(user)
  end

  def page
    Nokogiri::HTML(response.body)
  end

  it 'opens from links to the old page' do
    get '/admin/access_overviews'
    expect(response).to redirect_to(entry_path)

    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it 'is linked from the Access menu and suggested on the access admin pages' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)

    [admin_access_controls_path, admin_roles_path, admin_user_groups_path, admin_collections_path].each do |path|
      get path

      expect(response).to have_http_status(:ok), path
      getting_started = page.css("#warehouse-administration-submenu a[href='#{entry_path}']")
      expect(getting_started.map { |link| link.text.strip }).to include('Getting Started'), path
      expect(page.css("#support-submenu a[href='#{entry_path}']")).to be_one, path
    end
  end

  it 'keeps the Warehouse Admin menu open, but not on other help' do
    get '/admin/access_overviews'
    follow_redirect!
    expect(page.css('#warehouse-administration-submenu.show')).to be_one

    get '/kb/clients/duplicate-clients'
    expect(page.css('#warehouse-administration-submenu')).to be_one
    expect(page.css('#warehouse-administration-submenu.show')).to be_empty
  end
end

# The help that replaced the HMIS admin Getting Started page
RSpec.describe 'HMIS access controls help', type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let(:user) { create(:acl_user) }
  let(:entry_path) { '/kb/administration/access/hmis-access-controls' }

  before do
    # Grants HMIS admin access to the user signed in to the warehouse
    create_access_control(Hmis::User.find(user.id), [])
    sign_in(user)
  end

  def page
    Nokogiri::HTML(response.body)
  end

  it 'opens from links to the old page' do
    get '/hmis_admin/access_overviews'
    expect(response).to redirect_to(entry_path)

    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it 'is linked from the Access menu and suggested on the HMIS access admin pages' do
    create(:app_config_property, key: 'kb/help_link_enabled', value: true)
    admin_paths = [
      hmis_admin_access_controls_path,
      hmis_admin_roles_path,
      hmis_admin_user_groups_path,
      hmis_admin_groups_path,
      hmis_admin_users_path,
    ]

    admin_paths.each do |path|
      get path

      expect(response).to have_http_status(:ok), path
      getting_started = page.css("#hmis-admin-submenu a[href='#{entry_path}']")
      expect(getting_started.map { |link| link.text.strip }).to eq(['Getting Started']), path
      expect(page.css("#support-submenu a[href='#{entry_path}']")).to be_one, path
    end
  end

  it 'keeps the HMIS Admin menu open, but not on other help' do
    get entry_path
    expect(page.css('#hmis-admin-submenu.show')).to be_one

    ['/kb/clients/duplicate-clients', '/kb/administration/access/warehouse-access-controls'].each do |path|
      get path
      expect(page.css('#hmis-admin-submenu')).to be_one, path
      expect(page.css('#hmis-admin-submenu.show')).to be_empty, path
    end
  end
end
