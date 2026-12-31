###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative './admin_users_search_spec_context'

RSpec.describe Admin::UsersController, type: :request do
  let!(:user) { create(:acl_user) }
  let!(:admin_user) { create(:acl_user, first_name: 'Admin', last_name: 'User') }
  let!(:other_admin) { create(:acl_user) }
  let!(:admin_role) { create :admin_role }
  let!(:user_to_find) { create(:acl_user, first_name: 'Alice', last_name: 'Smith') }
  let!(:no_data_source_collection) { create :collection }

  before(:each) do
    setup_access_control(admin_user, admin_role, no_data_source_collection)
    setup_access_control(other_admin, admin_role, no_data_source_collection)
  end

  include_context 'admin users search'

  describe 'GET edit' do
    before(:each) do
      sign_in admin_user
      get edit_admin_user_path(user)
    end

    it 'assigns user' do
      expect(assigns(:user)).to eq user
    end

    it 'renders edit' do
      expect(response).to render_template :edit
    end
  end

  describe 'DELETE disable' do
    before do
      sign_in admin_user
    end
    context 'when the user is valid' do
      it 'disables the user' do
        expect do
          delete admin_user_path(user)
        end.to change { User.active.count }.by(-1)

        user.reload
        expect(user.active).to eq(false)
      end
    end

    context 'when the user is invalid' do
      before do
        user.update_column(:email, 'invalid-email') # skip validations
      end

      it 'still disables the user' do
        delete admin_user_path(user)

        user.reload
        expect(user.active).to eq(false)
      end
    end
  end

  describe 'PUT update' do
    before do
      sign_in admin_user
    end
    context 'when the save is rejected', :devise_only do
      let(:target) { create(:acl_user) }

      it 'shows the form problems message on the edit page only' do
        patch admin_user_path(target), params: { user: { email: '' } }
        expect(response).to render_template(:edit)
        expect(response.body).to include('Please review the form problems below')

        get admin_users_path
        expect(response.body).not_to include('Please review the form problems below')
      end
    end

    context 'when the admin turns off 2FA for a user who has it', :devise_only do
      let!(:user_2fa) { create(:user_2fa) }
      let!(:device) do
        user_2fa.two_factors_memorized_devices.create!(uuid: SecureRandom.uuid, name: 'Laptop', expires_at: 1.week.from_now)
      end

      it 'clears the OTP secret and deletes remembered devices' do
        patch admin_user_path(user_2fa), params: { user: { otp_required_for_login: 'false' } }

        user_2fa.reload
        expect(user_2fa.otp_secret).to be_nil
        expect(user_2fa.otp_required_for_login).to be(false)
        expect(user_2fa.confirmed_2fa).to eq(0)
        expect(TwoFactorsMemorizedDevice.where(id: device.id)).not_to exist
      end
    end

    context 'when the admin saves a user who is partway through 2FA setup', :devise_only do
      let!(:mid_setup) do
        create(:user_2fa, otp_required_for_login: false, confirmed_2fa: 1)
      end
      let!(:secret) { mid_setup.otp_secret }

      it 'keeps the in-progress secret' do
        patch admin_user_path(mid_setup), params: { user: { first_name: 'Renamed', otp_required_for_login: 'false' } }

        mid_setup.reload
        expect(mid_setup.first_name).to eq('Renamed')
        expect(mid_setup.otp_secret).to eq(secret)
        expect(mid_setup.confirmed_2fa).to eq(1)
      end
    end

    context 'when the admin saves a user whose 2FA was turned off but is still confirmed', :devise_only do
      let!(:confirmed_off) do
        create(:user_2fa, otp_required_for_login: false, confirmed_2fa: 2)
      end
      let!(:device) do
        confirmed_off.two_factors_memorized_devices.create!(uuid: SecureRandom.uuid, name: 'Laptop', expires_at: 1.week.from_now)
      end

      it 'clears the OTP secret and deletes remembered devices' do
        patch admin_user_path(confirmed_off), params: { user: { otp_required_for_login: 'false' } }

        confirmed_off.reload
        expect(confirmed_off.otp_secret).to be_nil
        expect(confirmed_off.confirmed_2fa).to eq(0)
        expect(TwoFactorsMemorizedDevice.where(id: device.id)).not_to exist
      end
    end

    context 'when updating vi-spdat notifications' do
      let(:updated_user) { User.not_system.first }
      before(:each) do
        patch admin_user_path(updated_user), params: { user: { notify_on_vispdat_completed: '1' } }
      end
      it 'flips to true' do
        expect(updated_user.reload.notify_on_vispdat_completed).to be true
      end
    end

    context 'when the submitted agency does not exist' do
      let!(:agency) { create(:agency) }
      let(:updated_user) { create(:acl_user, agency_id: agency.id) }

      it 'keeps the existing agency and re-renders the form' do
        patch admin_user_path(updated_user), params: { user: { agency_id: agency.id + 1_000 } }

        expect(updated_user.reload.agency_id).to eq(agency.id)
        expect(response).to render_template :edit
      end

      it 'accepts a real agency' do
        other = create(:agency)
        patch admin_user_path(updated_user), params: { user: { agency_id: other.id } }

        expect(updated_user.reload.agency_id).to eq(other.id)
      end
    end

    context 'when updating new client notifications' do
      let(:updated_user) { User.not_system.first }

      before(:each) do
        patch admin_user_path(updated_user), params: { user: { notify_on_client_added: '1' } }
      end

      it 'flips to true' do
        expect(updated_user.reload.notify_on_client_added).to be true
      end
    end

    context 'when updating user from Role-Based to ACLs' do
      let!(:legacy_user)  { create :user }
      let!(:user_group)   { create :user_group }
      let!(:role)         { create :role }
      let!(:access_group) { create :access_group }

      it 'updated user keeps fields' do
        user_group.add(legacy_user)
        legacy_user.legacy_roles << role
        legacy_user.access_groups << access_group
        legacy_user.save!
        # Ensure the original user is using role-based permissions and is assigned the user group
        expect(legacy_user.permission_context).to eq('role_based')
        expect(legacy_user.user_group_ids).to eq([user_group.id])
        expect(legacy_user.legacy_role_ids).to eq([role.id])
        expect(legacy_user.access_group_ids.include?(access_group.id)).to be true
        # The Role-Based user edit form does not include a field for user_group_ids. As a result, it will
        # not be included in the parameters sent when switching from Role-Based permissions to ACLs
        patch admin_user_path(legacy_user), params: { user: { permission_context: 'acls', access_group_ids: [access_group.id] } }
        # Ensure the updated user is using ACLs and is still assigned the user group
        expect(legacy_user.reload.permission_context).to eq('acls')
        expect(legacy_user.reload.user_group_ids).to eq([user_group.id])
        expect(legacy_user.reload.legacy_role_ids).to eq([role.id])
        expect(legacy_user.reload.access_group_ids.include?(access_group.id)).to be true
      end
    end

    context 'when updating user from ACLs to Role-Based' do
      let!(:acl_user)   { create(:acl_user) }
      let!(:user_group) { create :user_group }
      let!(:role)       { create :role }
      let!(:access_group) { create :access_group }

      it 'updated user keeps fields' do
        user_group.add(acl_user)
        acl_user.legacy_roles << role
        acl_user.access_groups << access_group
        acl_user.save!
        # Ensure the original user is using role-based permissions and is assigned the user group
        expect(acl_user.permission_context).to eq('acls')
        expect(acl_user.user_group_ids).to eq([user_group.id])
        expect(acl_user.legacy_role_ids).to eq([role.id])
        expect(acl_user.access_group_ids.include?(access_group.id)).to be true
        # The ACL user edit form includes a field for user_group_ids. As a result, it will be
        # included in the parameters sent when switching from ACLs to Role-Based permissions
        patch admin_user_path(acl_user), params: { user: { permission_context: 'role_based', user_group_ids: [user_group.id] } }
        # Ensure the updated user is using ACLs and is still assigned the user group
        expect(acl_user.reload.permission_context).to eq('role_based')
        expect(acl_user.reload.user_group_ids).to eq([user_group.id])
        expect(acl_user.reload.legacy_role_ids).to eq([role.id])
        expect(acl_user.reload.access_group_ids.include?(access_group.id)).to be true
      end
    end

    context 'when HMIS is enabled' do
      before do
        allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true)
      end

      it 'syncs HUD users with the previous email after a successful update' do
        updated_user = create(:acl_user, email: 'old@example.com')
        expect_any_instance_of(User).to receive(:sync_to_hud_users).with(previous_email: 'old@example.com')

        patch admin_user_path(updated_user), params: { user: { email: 'new@example.com' } }
      end

      it 'does not sync HUD users when the update fails' do
        updated_user = create(:acl_user, email: 'old@example.com')
        expect_any_instance_of(User).not_to receive(:sync_to_hud_users)
        allow_any_instance_of(User).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(updated_user))
        allow_any_instance_of(Admin::UsersController).to receive(:render)

        patch admin_user_path(updated_user), params: { user: { email: 'invalid-email' } }
      end
    end
  end

  describe 'granting an administrative role' do
    let(:password) { Digest::SHA256.hexdigest('abcd1234abcd1234') }
    let(:collection) { no_data_source_collection }
    let(:admin_grant_role) { create(:role, name: 'Client Editor', can_edit_clients: true) }
    let(:role_name) { admin_grant_role.name }
    let(:plain_role) { create(:role, name: 'Viewer', can_view_clients: true) }
    let(:super_role) { create(:role, name: 'Super Admin', can_edit_users: true) }
    let(:admin_group) { group_with_role(admin_grant_role) }
    let(:plain_group) { group_with_role(plain_role) }

    before { sign_in admin_user }

    def group_with_role(role)
      create(:user_group).tap { |group| create(:access_control, role: role, collection: collection, user_group: group) }
    end

    def stored_state(account)
      account.reload
      [account.permission_context, account.user_group_ids.sort, account.legacy_role_ids.sort]
    end

    def warning_text
      Nokogiri::HTML(response.body).at_css('.alert-warning').text.squish
    end

    shared_examples 'a save that asks for the password' do
      let!(:state_before) { stored_state(target) }

      it 'shows the confirm page on confirm and saves nothing' do
        post confirm_admin_user_path(target), params: { user: submitted }

        expect(response).to render_template(:confirm)
        expect(warning_text).to include(role_name)
        expect(stored_state(target)).to eq(state_before)
      end

      [{}, { confirmation_password: 'wrong' }].each do |extra|
        it "saves nothing on update given #{extra.presence || 'no password'}", :devise_only do
          patch admin_user_path(target), params: { user: submitted.merge(extra) }

          expect(response).to render_template(:confirm)
          expect(flash[:error]).to eq('User not updated. Incorrect password')
          expect(stored_state(target)).to eq(state_before)
        end
      end
    end

    context 'when copying groups from a user in an administrative group' do
      let(:target) { create(:acl_user) }
      let(:source) { create(:acl_user).tap { |account| admin_group.add(account) } }
      let(:submitted) { { copy_form_id: source.id } }

      include_examples 'a save that asks for the password'

      it 'copies the groups with the correct password', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.user_groups).to contain_exactly(admin_group)
      end

      it 'copies the groups without a password when sign-in is external', :jwt_only do
        patch admin_user_path(target), params: { user: submitted }

        expect(target.reload.user_groups).to contain_exactly(admin_group)
      end

      it 'names the access control, not a role, because the role comes from a group' do
        post confirm_admin_user_path(target), params: { user: submitted }

        expect(warning_text).to include('By assigning the access control containing the role')
      end
    end

    context 'when copying groups from a user in a system group that grants an administrative role' do
      let(:system_group) { group_with_role(admin_grant_role).tap { |group| group.update!(system: true) } }
      let(:target) { create(:acl_user) }
      let(:source) { create(:acl_user).tap { |account| system_group.add(account) } }
      let(:submitted) { { copy_form_id: source.id } }

      include_examples 'a save that asks for the password'
    end

    context 'when copying groups that grant nothing administrative' do
      let(:target) { create(:acl_user) }
      let(:source) { create(:acl_user).tap { |account| plain_group.add(account) } }

      it 'copies without a password' do
        patch admin_user_path(target), params: { user: { copy_form_id: source.id } }

        expect(target.reload.user_groups).to contain_exactly(plain_group)
      end
    end

    context 'when the user already has a super-admin role in effect' do
      let(:super_group) { group_with_role(super_role) }
      let(:target) { create(:acl_user).tap { |account| super_group.add(account) } }
      let(:source) { create(:acl_user).tap { |account| admin_group.add(account) } }

      it 'copies without a password' do
        patch admin_user_path(target), params: { user: { copy_form_id: source.id, user_group_ids: [super_group.id] } }

        expect(target.reload.user_groups).to contain_exactly(super_group, admin_group)
      end
    end

    context 'when an ACL user is given an administrative group' do
      let(:target) { create(:acl_user) }
      let(:submitted) { { user_group_ids: [admin_group.id] } }

      include_examples 'a save that asks for the password'

      it 'shows the refusal on the confirm page only', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: 'wrong') }
        expect(response.body).to include('User not updated. Incorrect password')

        get admin_users_path
        expect(response.body).not_to include('User not updated. Incorrect password')
      end

      it 'adds the group with the correct password', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.user_groups).to contain_exactly(admin_group)
      end

      it 'adds a group that grants nothing administrative without a password' do
        patch admin_user_path(target), params: { user: { user_group_ids: [plain_group.id] } }

        expect(target.reload.user_groups).to contain_exactly(plain_group)
      end

      it 'saves and returns to the edit page when the form is submitted with nothing administrative' do
        post confirm_admin_user_path(target), params: { user: { first_name: 'Renamed', user_group_ids: [plain_group.id] } }

        expect(response).to redirect_to(edit_admin_user_path(target))
        expect(target.reload.first_name).to eq('Renamed')
        expect(target.user_groups).to contain_exactly(plain_group)
      end
    end

    context 'when a role-based user in an administrative group switches to ACLs' do
      let(:target) { create(:user).tap { |account| admin_group.add(account) } }
      let(:submitted) { { permission_context: 'acls' } }

      include_examples 'a save that asks for the password'

      it 'switches with the correct password', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.permission_context).to eq('acls')
        expect(target.user_groups).to contain_exactly(admin_group)
      end

      it 'switches a user whose groups grant nothing administrative without a password' do
        other = create(:user).tap { |account| plain_group.add(account) }

        patch admin_user_path(other), params: { user: submitted }

        expect(other.reload.permission_context).to eq('acls')
      end

      it 'does not store groups submitted along with the switch' do
        other = create(:user).tap { |account| plain_group.add(account) }

        patch admin_user_path(other), params: { user: submitted.merge(user_group_ids: [admin_group.id]) }

        expect(other.reload.permission_context).to eq('acls')
        expect(other.user_groups).to contain_exactly(plain_group)
      end
    end

    context 'when a role-based user in a system group that grants an administrative role switches to ACLs' do
      let(:system_group) { group_with_role(admin_grant_role).tap { |group| group.update!(system: true) } }
      let(:target) { create(:user).tap { |account| system_group.add(account) } }
      let(:submitted) { { permission_context: 'acls' } }

      include_examples 'a save that asks for the password'
    end

    context 'when a role-based user switches to ACLs while copying an administrative group' do
      let(:target) { create(:user) }
      let(:source) { create(:acl_user).tap { |account| admin_group.add(account) } }
      let(:submitted) { { permission_context: 'acls', copy_form_id: source.id } }

      include_examples 'a save that asks for the password'

      it 'switches and copies with the correct password', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.permission_context).to eq('acls')
        expect(target.user_groups).to contain_exactly(admin_group)
      end
    end

    context 'when an ACL user with a stored administrative legacy role switches to role-based' do
      let(:target) { create(:acl_user).tap { |account| account.legacy_roles << admin_grant_role } }
      let(:submitted) { { permission_context: 'role_based' } }

      include_examples 'a save that asks for the password'

      it 'names the role, not an access control, because the role is a legacy role' do
        post confirm_admin_user_path(target), params: { user: submitted }

        expect(warning_text).to include('By assigning the role Client Editor')
        expect(warning_text).not_to include('access control')
      end

      it 'switches with the correct password and keeps the stored role', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.permission_context).to eq('role_based')
        expect(target.legacy_roles).to contain_exactly(admin_grant_role)
      end

      it 'switches without a password when the stored role is not administrative' do
        other = create(:acl_user).tap { |account| account.legacy_roles << plain_role }

        patch admin_user_path(other), params: { user: submitted }

        expect(other.reload.permission_context).to eq('role_based')
      end
    end

    ['other', ''].each do |context_value|
      context "when an ACL user is given permission_context #{context_value.inspect} and an administrative legacy role" do
        let(:target) { create(:acl_user) }
        let(:submitted) { { permission_context: context_value, legacy_role_ids: [admin_grant_role.id] } }

        include_examples 'a save that asks for the password'
      end

      context "when an ACL user with a stored administrative legacy role is given only permission_context #{context_value.inspect}" do
        let(:target) { create(:acl_user).tap { |account| account.legacy_roles << admin_grant_role } }
        let(:submitted) { { permission_context: context_value } }

        include_examples 'a save that asks for the password'
      end
    end

    context 'when a role-based user is given an administrative legacy role' do
      let(:target) { create(:user) }
      let(:submitted) { { legacy_role_ids: [admin_grant_role.id] } }

      include_examples 'a save that asks for the password'

      it 'adds the role with the correct password', :devise_only do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.legacy_roles).to contain_exactly(admin_grant_role)
      end
    end

    context 'when a role-based user is given an administrative group that has no effect for them' do
      let(:target) { create(:user) }
      let(:submitted) { { user_group_ids: [admin_group.id] } }

      include_examples 'a save that asks for the password'
    end

    context 'when an ACL user is given an administrative legacy role that has no effect for them' do
      let(:target) { create(:acl_user) }
      let(:submitted) { { legacy_role_ids: [admin_grant_role.id] } }

      include_examples 'a save that asks for the password'
    end

    context 'when an ACL user holds a super-admin role only as a legacy role' do
      let(:target) { create(:acl_user).tap { |account| account.legacy_roles << super_role } }
      let(:submitted) { { user_group_ids: [admin_group.id] } }

      include_examples 'a save that asks for the password'
    end

    context 'when a role-based user holds a super-admin role only through a group' do
      let(:super_group) { group_with_role(super_role) }
      let(:target) { create(:user).tap { |account| super_group.add(account) } }
      let(:submitted) { { legacy_role_ids: [admin_grant_role.id] } }

      include_examples 'a save that asks for the password'
    end

    context 'when the confirm page is shown again after a wrong password', :devise_only do
      let(:target) { create(:acl_user) }
      let(:typed) { 'typed-distinctive-value' }

      it 'leaves the typed password out of the page and keeps the other fields' do
        patch admin_user_path(target), params: { user: { first_name: 'Carried', user_group_ids: [admin_group.id], confirmation_password: typed } }

        page = Nokogiri::HTML(response.body)
        expect(response).to render_template(:confirm)
        expect(response.body).not_to include(typed)
        expect(page.at_css('input[type="hidden"][name="user[first_name]"]')['value']).to eq('Carried')
        expect(page.at_css('input[type="hidden"][name="user[user_group_ids][]"]')['value']).to eq(admin_group.id.to_s)
      end
    end

    context 'when system notifications are chosen along with an administrative group', :devise_only do
      let(:target) { create(:acl_user) }
      let(:alerts) { create_list(:alert_definition, 2) }

      it 'saves the choices when the confirm page is submitted' do
        submitted = { user_group_ids: [admin_group.id], system_contact_attributes: { alert_definition_ids: ['', *alerts.map(&:id)] } }
        post confirm_admin_user_path(target), params: { user: submitted }
        fields = Nokogiri::HTML(response.body).css('input[type="hidden"][name^="user["]').map { |input| [input['name'], input['value']] }

        patch admin_user_path(target), params: URI.encode_www_form(fields + [['user[confirmation_password]', password]])

        saved = User.find(target.id)
        expect(saved.user_groups).to contain_exactly(admin_group)
        expect(saved.system_contact.alert_definition_ids).to match_array(alerts.map(&:id))
      end
    end

    context 'while impersonating', :devise_only do
      let(:target) { create(:acl_user) }
      let(:impersonated_password) { Digest::SHA256.hexdigest('target-password-0000') }
      let(:impersonated) { create(:acl_user, password: impersonated_password, password_confirmation: impersonated_password) }
      let(:submitted) { { user_group_ids: [admin_group.id] } }

      before do
        setup_access_control(admin_user, create(:role, can_impersonate_users: true), collection)
        setup_access_control(impersonated, create(:role, can_edit_users: true), collection)
        post impersonate_admin_user_path(admin_user, become_id: impersonated.id)
        expect(session[:impersonated_user_id]).to eq(impersonated.id)
      end

      def sign_in_externally(account)
        create(:oauth_identity, user: account)
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('OKTA_DOMAIN').and_return('idp.example.test')
      end

      def password_field
        Nokogiri::HTML(response.body).at_css('input[type="password"][name="user[confirmation_password]"]')
      end

      it 'refuses the impersonated user\'s password' do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: impersonated_password) }

        expect(response).to render_template(:confirm)
        expect(target.reload.user_groups).to be_empty
      end

      it 'accepts the signed-in admin\'s password' do
        patch admin_user_path(target), params: { user: submitted.merge(confirmation_password: password) }

        expect(target.reload.user_groups).to contain_exactly(admin_group)
      end

      it 'asks a local admin for the password when the impersonated user signs in externally' do
        sign_in_externally(impersonated)

        patch admin_user_path(target), params: { user: submitted }

        expect(response).to render_template(:confirm)
        expect(password_field).to be_present
        expect(target.reload.user_groups).to be_empty
      end

      it 'asks an externally signed-in admin for no password when the impersonated user is local' do
        sign_in_externally(admin_user)

        post confirm_admin_user_path(target), params: { user: submitted }
        expect(response).to render_template(:confirm)
        expect(password_field).to be_nil

        patch admin_user_path(target), params: { user: submitted }
        expect(target.reload.user_groups).to contain_exactly(admin_group)
      end
    end

    context 'when the user already holds the administrative role' do
      it 'saves an ACL user without a password when the group is unchanged' do
        target = create(:acl_user).tap { |account| admin_group.add(account) }

        patch admin_user_path(target), params: { user: { first_name: 'Renamed', user_group_ids: [admin_group.id] } }

        expect(target.reload.first_name).to eq('Renamed')
      end

      it 'saves an ACL user without a password when the stored legacy role is submitted again', :devise_only do
        target = create(:acl_user).tap { |account| account.legacy_roles << admin_grant_role }

        patch admin_user_path(target), params: { user: { first_name: 'Renamed', legacy_role_ids: [admin_grant_role.id] } }

        expect(target.reload.first_name).to eq('Renamed')
        expect(target.legacy_roles).to contain_exactly(admin_grant_role)
      end

      it 'switches to role-based without a password when ordinary legacy roles replace the stored administrative one', :devise_only do
        target = create(:acl_user).tap { |account| account.legacy_roles << admin_grant_role }

        patch admin_user_path(target), params: { user: { permission_context: 'role_based', legacy_role_ids: [plain_role.id] } }

        expect(target.reload.permission_context).to eq('role_based')
        expect(target.legacy_roles).to contain_exactly(plain_role)
      end

      it 'saves a role-based user without a password when the legacy role is unchanged' do
        target = create(:user).tap { |account| account.legacy_roles << admin_grant_role }

        patch admin_user_path(target), params: { user: { first_name: 'Renamed', legacy_role_ids: [admin_grant_role.id] } }

        expect(target.reload.first_name).to eq('Renamed')
      end
    end

    context 'when the copy source has been deactivated' do
      let(:target) { create(:acl_user) }
      let(:source) { create(:acl_user).tap { |account| admin_group.add(account) } }
      let!(:state_before) { stored_state(target) }

      before { source.update_column(:active, false) }

      [:confirm, :update].each do |action|
        it "re-renders the form and saves nothing on #{action}" do
          if action == :confirm
            post confirm_admin_user_path(target), params: { user: { copy_form_id: source.id } }
          else
            patch admin_user_path(target), params: { user: { copy_form_id: source.id } }
          end

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:edit)
          expect(stored_state(target)).to eq(state_before)
        end
      end
    end
  end

  describe 'User Search' do
    before do
      sign_in admin_user
    end

    # Required for the 'admin users search' shared context
    let!(:user_to_find) { create(:acl_user, first_name: 'Alice', last_name: 'Smith') }
    let!(:search_user1) { create(:acl_user, first_name: 'Alice', last_name: 'Smith', email: 'alice.smith@example.com') }
    let!(:search_user2) { create(:acl_user, first_name: 'Bob', last_name: 'Jones', email: 'bob.jones@example.com') }

    def query(text)
      post admin_user_search_queries_path, params: { q: text }
      follow_redirect!
    end

    it 'returns users matching first name' do
      query('Alice')
      expect(response.body).to include('Alice')
      expect(response.body).to include('Smith')
      expect(response.body).to include('alice.smith@example.com')
      expect(response.body).not_to include('Bob')
    end

    it 'returns users matching last name' do
      query('Jones')
      expect(response.body).to include('Bob')
      expect(response.body).to include('Jones')
      expect(response.body).to include('bob.jones@example.com')
      expect(response.body).not_to include('Alice')
    end

    it 'returns users matching email' do
      query('alice.smith@example.com')
      expect(response.body).to include('Alice')
      expect(response.body).to include('Smith')
      expect(response.body).to include('alice.smith@example.com')
      expect(response.body).not_to include('Bob')
    end

    it 'returns no users for non-matching query' do
      query('Nonexistent')
      expect(response.body).to include('No users found')
    end
  end
end
