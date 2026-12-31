###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::AccessControlsController, type: :request do
  include AccessControlSetup

  let!(:data_source) { create :data_source_fixed_id }
  let!(:organization) { create :grda_warehouse_hud_organization, OrganizationName: 'Open Shelter Org' }
  let!(:project) { create :grda_warehouse_hud_project, organization: organization }
  let!(:other_project) { create :grda_warehouse_hud_project, organization: organization }
  let!(:admin) { create :acl_user }
  let!(:project_collection) { create :collection, name: 'Matching Project Collection' }
  let!(:other_collection) { create :collection, name: 'Other Project Collection' }

  before do
    setup_access_control(admin, create(:role, can_edit_users: true), create(:collection, name: 'Admin Collection'))
    project_collection.set_viewables({ projects: [project.id] })
    other_collection.set_viewables({ projects: [other_project.id] })
    create(:access_control, collection: project_collection, role: create(:role), user_group: create(:user_group))
    create(:access_control, collection: other_collection, role: create(:role), user_group: create(:user_group))
    sign_in admin
  end

  def row_texts
    Nokogiri::HTML(response.body).css('table tbody tr').map { |tr| tr.text.squish }
  end

  it 'lists grant filters in the first column and user and entity filters in the second' do
    get admin_access_controls_path
    columns = Nokogiri::HTML(response.body).css('form .o-filtration__option > div').map { |column| column.css('select').map { |s| s['id'] } }
    expect(columns).to eq(
      [
        ['filter_user_group_id', 'filter_role_id', 'filter_collection_id'],
        ['filter_user_id', 'filter_data_source_id', 'filter_organization_id', 'filter_project_id', 'filter_coc_code'],
      ],
    )
  end

  it 'lists only access controls whose collection contains the filtered project' do
    get admin_access_controls_path, params: { filter: { project_id: project.id } }
    expect(row_texts).to include(a_string_including('Matching Project Collection'))
    expect(row_texts).not_to include(a_string_including('Other Project Collection'))
  end

  it 'loads project options separately, passing the selected project' do
    get admin_access_controls_path, params: { filter: { project_id: project.id } }
    select = Nokogiri::HTML(response.body).at_css('#filter_project_id')
    expect(select.css('option').map { |o| o['value'] }).to eq([''])
    expect(select['data-collection-path']).to eq(project_options_admin_access_controls_path(selected_project_ids: [project.id]))
  end

  it 'links only user groups that the group edit page can open' do
    role = create(:role, can_view_clients: true)
    {
      'Linked Group' => create(:user_group, name: 'Linked Group'),
      'System Group' => create(:user_group, name: 'System Group', system: true),
      'Sourced Group' => create(:user_group, name: 'Sourced Group', source: create(:user)),
    }.each_value { |group| create(:access_control, user_group: group, role: role, collection: project_collection) }

    get admin_access_controls_path

    cell = ->(name) { Nokogiri::HTML(response.body).css('table tbody tr td:first-child').find { |td| td.text.squish == name } }
    expect(cell.call('System Group').at_css('a')).to be_nil
    expect(cell.call('Sourced Group').at_css('a')).to be_nil
    expect(cell.call('Linked Group').at_css('a')['href']).to eq(edit_admin_user_group_path(UserGroup.find_by!(name: 'Linked Group')))
  end

  it 'does not list, open, change, or delete an access control whose role, collection, and group are all system' do
    system_role = create(:role, name: 'Hidden System Role', system: true)
    system_control = create(
      :access_control,
      role: system_role,
      collection: create(:collection, system: ['Entities']),
      user_group: create(:user_group, system: true),
    )

    get admin_access_controls_path
    expect(row_texts).to include(a_string_including('Matching Project Collection'))
    expect(row_texts).not_to include(a_string_including('Hidden System Role'))

    [
      -> { get edit_admin_access_control_path(system_control) },
      -> { patch admin_access_control_path(system_control), params: { access_control: { collection_id: other_collection.id } } },
      -> { delete admin_access_control_path(system_control) },
    ].each do |send_request|
      sign_in admin
      send_request.call
      expect(response).to have_http_status(:not_found)
    end

    expect(AccessControl.find_by(id: system_control.id)&.collection_id).to eq(system_control.collection_id)
  end

  describe 'project options' do
    def options
      Nokogiri::HTML(response.body).css('option')
    end

    it 'lists projects the admin has no access to and marks the selected project' do
      post project_options_admin_access_controls_path, params: { selected_project_ids: [project.id.to_s] }
      expect(options.map { |o| o['value'].to_i }).to contain_exactly(project.id, other_project.id)
      expect(options.select { |o| o['selected'] }.map { |o| o['value'].to_i }).to eq([project.id])
    end

    it 'does not list projects for a user who cannot edit users' do
      non_admin = create(:acl_user)
      setup_access_control(non_admin, create(:role, can_view_projects: true), create(:collection))
      sign_in non_admin
      post project_options_admin_access_controls_path
      expect(response).to redirect_to(root_path)
    end

    it 'shows confidential project and organization names to users who cannot view confidential names' do
      confidential_organization = create(:grda_warehouse_hud_organization, OrganizationName: 'Secret Shelter Org', confidential: true)
      confidential_project = create(:grda_warehouse_hud_project, organization: confidential_organization, ProjectName: 'Secret Project', confidential: true)
      post project_options_admin_access_controls_path
      group_labels = Nokogiri::HTML(response.body).css('optgroup').map { |g| g['label'] }
      expect(group_labels).to include(a_string_including('Secret Shelter Org'))
      expect(options.to_h { |o| [o['value'].to_i, o.text] }).to include(confidential_project.id => 'Secret Project')
    end
  end

  describe 'organization options' do
    let!(:confidential_organization) { create(:grda_warehouse_hud_organization, OrganizationName: 'Secret Shelter Org', confidential: true) }

    def organization_option_texts
      Nokogiri::HTML(response.body).css('#filter_organization_id option').to_h { |o| [o['value'].to_i, o.text] }
    end

    it 'shows confidential organization names to users who cannot view confidential names' do
      get admin_access_controls_path
      expect(organization_option_texts).to include(
        confidential_organization.id => 'Secret Shelter Org',
        organization.id => organization.OrganizationName,
      )
    end
  end

  it 'offers CoC codes that a collection lists even when no project uses them' do
    coc_lookup = create(:lookup_coc, coc_code: 'XX-502', official_name: 'Fake CoC 502')
    unused_lookup = create(:lookup_coc, coc_code: 'XX-503', official_name: 'Fake CoC 503')
    create(:collection).set_viewables({ coc_codes: [coc_lookup.id] })
    get admin_access_controls_path
    options = Nokogiri::HTML(response.body).css('#filter_coc_code option').map { |o| o['value'] }
    expect(options).to include('XX-502')
    expect(options).not_to include(unused_lookup.coc_code)
  end

  it 'does not offer CoC codes that only a legacy access group lists' do
    collection_lookup = create(:lookup_coc, coc_code: 'XX-502', official_name: 'Fake CoC 502')
    legacy_lookup = create(:lookup_coc, coc_code: 'XX-504', official_name: 'Fake CoC 504')
    create(:collection).set_viewables({ coc_codes: [collection_lookup.id] })
    GrdaWarehouse::GroupViewableEntity.create!(access_group: create(:access_group), entity: legacy_lookup)
    get admin_access_controls_path
    options = Nokogiri::HTML(response.body).css('#filter_coc_code option').map { |o| o['value'] }
    expect(options).to eq(['', 'XX-502'])
  end

  it 'does not offer a blank CoC code' do
    create(:hud_project_coc, ProjectID: project.ProjectID, data_source_id: data_source.id, CoCCode: '')
    create(:hud_project_coc, ProjectID: other_project.ProjectID, data_source_id: data_source.id, CoCCode: 'XX-600')
    get admin_access_controls_path
    options = Nokogiri::HTML(response.body).css('#filter_coc_code option').map { |o| o['value'] }
    expect(options).to eq(['', 'XX-600'])
  end

  it 'lists every access control when the filter is empty' do
    get admin_access_controls_path, params: { filter: { project_id: '' } }
    expect(row_texts).to include(
      a_string_including('Matching Project Collection'),
      a_string_including('Other Project Collection'),
    )
  end

  describe 'audit history' do
    let(:auditor) { create :acl_user }
    let(:editor) { create :acl_user }

    def history_links
      Nokogiri::HTML(response.body).css("a[href='#{audits_admin_access_controls_path}']")
    end

    def crumb_links
      Nokogiri::HTML(response.body).css(".crumbs a[href='#{admin_access_controls_path}']")
    end

    before do
      setup_access_control(auditor, create(:role, can_audit_users: true), create(:collection))
      setup_access_control(editor, create(:role, can_edit_users: true), create(:collection))
    end

    it 'shows the history page to a user who can audit users but not edit them' do
      sign_in auditor
      get audits_admin_access_controls_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Access Controls Audit History')
    end

    it 'omits the link back to access control administration for a user who can audit users but not edit them' do
      sign_in auditor
      get audits_admin_access_controls_path
      expect(crumb_links.size).to eq(0)
    end

    it 'links back to access control administration for a user who can edit and audit users' do
      setup_access_control(editor, create(:role, can_audit_users: true), create(:collection))
      sign_in editor
      get audits_admin_access_controls_path
      expect(crumb_links.size).to eq(1)
    end

    it 'queues the history render for a user who can audit users but not edit them' do
      sign_in auditor
      expect do
        post render_audits_admin_access_controls_path, params: { render_id: 'history' }
      end.to have_enqueued_job(BackgroundRender::AccessControlsAuditsJob)
    end

    it 'refuses the history page to a user who can edit users but not audit them' do
      sign_in editor
      get audits_admin_access_controls_path
      expect(response).to redirect_to(editor.my_root_path)
    end

    it 'hides the History button from a user who can edit users but not audit them' do
      sign_in editor
      get admin_access_controls_path
      expect(response).to have_http_status(:ok)
      expect(history_links.size).to eq(0)
    end

    it 'shows the History button to a user who can edit and audit users' do
      setup_access_control(editor, create(:role, can_audit_users: true), create(:collection))
      sign_in editor
      get admin_access_controls_path
      expect(history_links.size).to eq(1)
    end
  end

  describe 'granting an administrative role' do
    let(:password) { Digest::SHA256.hexdigest('abcd1234abcd1234') }
    let(:admin_role) { create(:role, name: 'Granted Admin', can_edit_users: true) }
    let(:plain_role) { create(:role, name: 'Viewer', can_view_clients: true) }
    let(:group) { create(:user_group).tap { |user_group| user_group.add(create(:user)) } }
    let(:empty_group) { create(:user_group) }

    def response_page
      Nokogiri::HTML(response.body)
    end

    def grant(role:, user_group:, **extra)
      post admin_access_controls_path, params: { access_control: { role_id: role.id, collection_id: project_collection.id, user_group_id: user_group.id, **extra } }
    end

    [{}, { confirmation_password: 'wrong' }].each do |extra|
      it "creates nothing for a group with members given #{extra.presence || 'no password'}", :devise_only do
        grant(role: admin_role, user_group: group, **extra)

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: group.id)).to be_empty
        expect(response_page.at_css('input[type="password"][name="access_control[confirmation_password]"]')).to be_present
      end
    end

    it 'names the refusal by whether a password was given', :devise_only do
      grant(role: admin_role, user_group: group)
      expect(response_page.text.squish).to include('Confirm your password to grant the Granted Admin role')

      grant(role: admin_role, user_group: group, confirmation_password: 'wrong')
      expect(response_page.text.squish).to include('Access control not saved. Incorrect password')
    end

    it 'keeps the selections and does not repeat a refused password in the page', :devise_only do
      typed = 'typed-distinctive-value'

      grant(role: admin_role, user_group: group, confirmation_password: typed)

      selected = response_page.css('select option[selected]').map { |option| option['value'].to_i }
      expect(selected).to contain_exactly(admin_role.id, project_collection.id, group.id)
      expect(response_page.at_css('input[type="password"][name="access_control[confirmation_password]"]')['value']).to be_nil
      expect(response.body).not_to include(typed)
    end

    describe 'ids sent with surrounding spaces', :devise_only do
      def grant_padded(role:, user_group:, **extra)
        post admin_access_controls_path, params: { access_control: { role_id: " #{role.id} ", collection_id: " #{project_collection.id} ", user_group_id: " #{user_group.id} ", **extra } }
      end

      it 'asks for the password like the plain ids' do
        grant_padded(role: admin_role, user_group: group)

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: group.id)).to be_empty
      end

      it 'creates the access control with the correct password' do
        grant_padded(role: admin_role, user_group: group, confirmation_password: password)

        expect(AccessControl.where(user_group_id: group.id).pluck(:role_id)).to eq([admin_role.id])
      end

      it 'refuses a group the form does not offer' do
        system_group = create(:user_group, system: true)

        grant_padded(role: plain_role, user_group: system_group)

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: system_group.id)).to be_empty
      end
    end

    it 'creates the access control with the correct password', :devise_only do
      grant(role: admin_role, user_group: group, confirmation_password: password)

      expect(AccessControl.where(user_group_id: group.id).pluck(:role_id)).to eq([admin_role.id])
    end

    it 'logs a refused password on a single line when the id carries a line break', :devise_only do
      allow(Rails.logger).to receive(:warn).and_call_original

      post "#{admin_access_controls_path}?id=7%0Asecond-line", params: { access_control: { role_id: admin_role.id, collection_id: project_collection.id, user_group_id: group.id, confirmation_password: 'wrong' } }

      expect(Rails.logger).to have_received(:warn).with(a_string_including('password confirmation failed', 'record_id=7')).once
      expect(Rails.logger).not_to have_received(:warn).with(a_string_including("\n"))
    end

    it 'logs a refused password and refuses the save when the id is a list', :devise_only do
      allow(Rails.logger).to receive(:warn).and_call_original

      post "#{admin_access_controls_path}?id[]=7&id[]=8", params: { access_control: { role_id: admin_role.id, collection_id: project_collection.id, user_group_id: group.id, confirmation_password: 'wrong' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(Rails.logger).to have_received(:warn).with(a_string_including('password confirmation failed', 'record_id=0')).once
      expect(AccessControl.where(user_group_id: group.id)).to be_empty
    end

    context 'while impersonating', :devise_only do
      let(:target_password) { Digest::SHA256.hexdigest('target-password-0000') }
      let(:target) { create(:acl_user, password: target_password, password_confirmation: target_password) }

      before do
        setup_access_control(admin, create(:role, can_impersonate_users: true), create(:collection, name: 'Impersonation Collection'))
        setup_access_control(target, create(:role, can_edit_users: true), create(:collection, name: 'Target Collection'))
        post impersonate_admin_user_path(admin, become_id: target.id)
      end

      it 'refuses the impersonated user\'s password' do
        grant(role: admin_role, user_group: group, confirmation_password: target_password)

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: group.id)).to be_empty
      end

      it 'accepts the signed-in admin\'s password' do
        grant(role: admin_role, user_group: group, confirmation_password: password)

        expect(AccessControl.where(user_group_id: group.id).pluck(:role_id)).to eq([admin_role.id])
      end
    end

    it 'creates the access control without a password when sign-in is external', :jwt_only do
      grant(role: admin_role, user_group: group)

      expect(AccessControl.where(user_group_id: group.id).pluck(:role_id)).to eq([admin_role.id])
    end

    it 'asks for the password when the only member of the group is inactive', :devise_only do
      inactive_group = create(:user_group).tap { |user_group| user_group.add(create(:user, active: false)) }

      grant(role: admin_role, user_group: inactive_group)

      expect(response).to have_http_status(:unprocessable_content)
      expect(AccessControl.where(user_group_id: inactive_group.id)).to be_empty
    end

    it 'needs no password for a group with no members' do
      grant(role: admin_role, user_group: empty_group)

      expect(AccessControl.where(user_group_id: empty_group.id).pluck(:role_id)).to eq([admin_role.id])
    end

    it 'needs no password for a role that is not administrative' do
      grant(role: plain_role, user_group: group)

      expect(AccessControl.where(user_group_id: group.id).pluck(:role_id)).to eq([plain_role.id])
    end

    it 'reports blank selections as validation errors' do
      expect do
        post admin_access_controls_path, params: { access_control: { role_id: '', collection_id: '', user_group_id: '' } }
      end.not_to change(AccessControl, :count)

      expect(response_page.css('.invalid-feedback, .error').map { |node| node.text.squish }).to include(a_string_including("can't be blank"))
    end

    it 'does not switch an access control to an administrative role without the password', :devise_only do
      access_control = create(:access_control, role: plain_role, collection: project_collection, user_group: group)

      patch admin_access_control_path(access_control), params: { access_control: { role_id: admin_role.id } }

      expect(access_control.reload.role).to eq(plain_role)
      expect(response_page.at_css('h1').text.squish).to eq("Edit Access Control #{access_control.name}")
    end

    it 'does not switch an administrative access control to a group with members without the password', :devise_only do
      access_control = create(:access_control, role: admin_role, collection: project_collection, user_group: empty_group)

      patch admin_access_control_path(access_control), params: { access_control: { user_group_id: group.id } }

      expect(access_control.reload.user_group).to eq(empty_group)
    end

    it 'switches to an administrative role with the correct password', :devise_only do
      access_control = create(:access_control, role: plain_role, collection: project_collection, user_group: group)

      patch admin_access_control_path(access_control), params: { access_control: { role_id: admin_role.id, confirmation_password: password } }

      expect(access_control.reload.role).to eq(admin_role)
    end

    it 'changes only the collection without a password' do
      access_control = create(:access_control, role: admin_role, collection: project_collection, user_group: group)

      patch admin_access_control_path(access_control), params: { access_control: { collection_id: other_collection.id } }

      expect(access_control.reload.collection).to eq(other_collection)
    end

    it 'changes only the collection of an access control that has a system role' do
      system_role = create(:role, name: 'System Role', system: true)
      access_control = create(:access_control, role: system_role, collection: project_collection, user_group: group)

      patch admin_access_control_path(access_control), params: { access_control: { collection_id: other_collection.id } }

      expect(access_control.reload.collection).to eq(other_collection)
    end

    describe 'values the form does not offer' do
      let(:system_group) { create(:user_group, name: 'System Group', system: true) }
      let(:sourced_group) { create(:user_group, name: 'Sourced Group', source: create(:user)) }

      it 'creates nothing for an empty system or source-backed group, even with the correct password' do
        [system_group, sourced_group].each do |user_group|
          grant(role: admin_role, user_group: user_group, confirmation_password: password)
          expect(response).to have_http_status(:unprocessable_content)
        end

        expect(AccessControl.where(user_group_id: [system_group.id, sourced_group.id])).to be_empty
      end

      it 'does not switch to an empty system or source-backed group' do
        access_control = create(:access_control, role: admin_role, collection: project_collection, user_group: empty_group)

        [system_group, sourced_group].each do |user_group|
          patch admin_access_control_path(access_control), params: { access_control: { user_group_id: user_group.id, confirmation_password: password } }
          expect(response).to have_http_status(:unprocessable_content)
        end

        expect(access_control.reload.user_group).to eq(empty_group)
      end

      describe 'editing an access control that already uses them' do
        def form_params(access_control)
          get edit_admin_access_control_path(access_control)
          response_page.css('select[name^="access_control["]').to_h do |select|
            [select['name'][/\[(\w+)\]/, 1], select.at_css('option[selected]')&.[]('value')]
          end
        end

        [
          ['system user_group_id', :user_group_id, -> { create(:user_group, name: 'Stored System Group', system: true) }],
          ['source-backed user_group_id', :user_group_id, -> { create(:user_group, name: 'Stored Sourced Group', source: create(:user)) }],
          ['role_id', :role_id, -> { create(:role, name: 'Stored System Role', system: true) }],
          ['collection_id', :collection_id, -> { create(:collection, user_id: create(:user).id) }],
        ].each do |label, attribute, build_value|
          it "keeps a stored #{label} when another field changes" do
            stored = instance_exec(&build_value)
            access_control = create(:access_control, role: plain_role, collection: project_collection, user_group: empty_group)
            access_control.update_columns(attribute => stored.id)

            changed = attribute == :collection_id ? { 'role_id' => create(:role, name: 'Other Role').id } : { 'collection_id' => other_collection.id }
            patch admin_access_control_path(access_control), params: { access_control: form_params(access_control).merge(changed) }

            access_control.reload
            expect(access_control.public_send(attribute)).to eq(stored.id)
            expect(access_control.public_send(changed.keys.first)).to eq(changed.values.first)
          end
        end

        it 'does not offer a source-backed group on the new or edit form' do
          sourced_group
          access_control = create(:access_control, role: plain_role, collection: project_collection, user_group: empty_group)

          [new_admin_access_control_path, edit_admin_access_control_path(access_control)].each do |path|
            get path
            offered = response_page.css('select[name="access_control[user_group_id]"] option').map { |option| option['value'] }
            expect(offered).to include(empty_group.id.to_s)
            expect(offered).not_to include(sourced_group.id.to_s)
          end
        end
      end

      describe 'an empty group the group page cannot edit', :devise_only do
        { 'system' => :system_group, 'source-backed' => :sourced_group }.each do |kind, group_name|
          context "when it is a #{kind} group" do
            let!(:access_control) { create(:access_control, role: plain_role, collection: project_collection, user_group: public_send(group_name)) }

            it 'needs the password to switch to an administrative role' do
              patch admin_access_control_path(access_control), params: { access_control: { role_id: admin_role.id } }

              expect(response).to have_http_status(:unprocessable_content)
              expect(access_control.reload.role).to eq(plain_role)
            end

            it 'switches to an administrative role with the correct password' do
              patch admin_access_control_path(access_control), params: { access_control: { role_id: admin_role.id, confirmation_password: password } }

              expect(access_control.reload.role).to eq(admin_role)
            end
          end
        end
      end

      it 'creates nothing for a system role' do
        post admin_access_controls_path, params: { access_control: { role_id: create(:role, system: true).id, collection_id: project_collection.id, user_group_id: empty_group.id } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: empty_group.id)).to be_empty
      end

      it 'creates nothing for a collection that is not general' do
        personal_collection = create(:collection, user_id: create(:user).id)

        post admin_access_controls_path, params: { access_control: { role_id: plain_role.id, collection_id: personal_collection.id, user_group_id: empty_group.id } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(AccessControl.where(user_group_id: empty_group.id)).to be_empty
      end
    end
  end
end
