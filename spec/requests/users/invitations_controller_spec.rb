###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Users::InvitationsController', :devise_only, type: :request do
  let(:admin_user) { create(:acl_user) }
  let(:admin_role) { create :admin_role }
  let(:no_data_source_collection) { create :collection }
  let(:agency) { create(:agency) }

  let(:invite_params) do
    {
      user: {
        first_name: 'John',
        last_name: 'Doe',
        email: 'john.doe@example.com',
        agency_id: agency.id,
      },
    }
  end

  describe 'inviting a user' do
    context 'when not signed in' do
      it 'redirects GET /users/invitation/new' do
        get new_user_invitation_path

        expect(response).to redirect_to(root_path)
      end

      it 'does not invite through POST /users/invitation' do
        expect do
          post user_invitation_path, params: invite_params
        end.not_to change(User, :count)

        expect(response).to redirect_to(root_path)
      end

      it 'does not invite through POST /users/invitations/confirm' do
        expect do
          post confirm_users_invitations_path, params: invite_params
        end.not_to change(User, :count)

        expect(response).to redirect_to(root_path)
      end
    end

    context 'when signed in without can_edit_users' do
      let(:user) { create(:acl_user) }

      before { sign_in user }

      it 'redirects GET /users/invitation/new' do
        get new_user_invitation_path

        expect(response).to redirect_to(user.my_root_path)
      end

      it 'does not invite through POST /users/invitation' do
        expect do
          post user_invitation_path, params: invite_params
        end.not_to change(User, :count)

        expect(response).to redirect_to(user.my_root_path)
      end

      it 'does not invite through POST /users/invitations/confirm' do
        expect do
          post confirm_users_invitations_path, params: invite_params
        end.not_to change(User, :count)

        expect(response).to redirect_to(user.my_root_path)
      end
    end

    context 'when signed in with can_edit_users' do
      before do
        sign_in admin_user
        setup_access_control(admin_user, admin_role, no_data_source_collection)
      end

      it 'renders GET /users/invitation/new' do
        get new_user_invitation_path

        expect(response).to have_http_status(:ok)
      end

      it 'invites through POST /users/invitation' do
        expect do
          post user_invitation_path, params: invite_params
        end.to change(User, :count).by(1)

        invited_user = User.find_by!(email: 'john.doe@example.com')
        expect(response).to redirect_to(edit_admin_user_path(invited_user))
      end

      it 'invites through POST /users/invitations/confirm' do
        expect do
          post confirm_users_invitations_path, params: invite_params
        end.to change(User, :count).by(1)

        invited_user = User.find_by!(email: 'john.doe@example.com')
        expect(response).to redirect_to(edit_admin_user_path(invited_user))
      end

      describe 'granting user groups' do
        let(:password) { Digest::SHA256.hexdigest('abcd1234abcd1234') }
        let(:admin_group) { admin_user.user_groups.first }
        let(:basic_role) { create(:role, can_view_clients: true) }
        let(:basic_group) do
          create(:user_group).tap do |group|
            create(:access_control, role: basic_role, collection: no_data_source_collection, user_group: group)
          end
        end

        def acl_invite_params(**overrides)
          invite_params.deep_merge(user: { permission_context: 'acls', user_group_ids: [] }.merge(overrides))
        end

        def invited_user
          User.find_by(email: 'john.doe@example.com')
        end

        it 'invites through POST /users/invitations/confirm with non-administrative groups' do
          post confirm_users_invitations_path, params: acl_invite_params(user_group_ids: [basic_group.id])

          expect(invited_user.user_groups).to contain_exactly(basic_group)
          expect(response).to redirect_to(edit_admin_user_path(invited_user))
        end

        it 'requires password confirmation to grant an administrative group through user_group_ids' do
          post confirm_users_invitations_path, params: acl_invite_params(user_group_ids: [admin_group.id])

          expect(invited_user).to be_nil
          expect(response).to render_template(:confirm)
        end

        it 'requires password confirmation to copy administrative groups through copy_form_id' do
          post confirm_users_invitations_path, params: acl_invite_params(copy_form_id: admin_user.id)

          expect(invited_user).to be_nil
          expect(response).to render_template(:confirm)
        end

        it 'leaves the typed password out of the confirm page and keeps the other fields' do
          typed = 'typed-distinctive-value'

          post confirm_users_invitations_path, params: acl_invite_params(user_group_ids: [admin_group.id], confirmation_password: typed)

          page = Nokogiri::HTML(response.body)
          expect(response).to render_template(:confirm)
          expect(response.body).not_to include(typed)
          expect(page.at_css('input[type="hidden"][name="user[first_name]"]')['value']).to eq('John')
          expect(page.at_css('input[type="hidden"][name="user[user_group_ids][]"]')['value']).to eq(admin_group.id.to_s)
        end

        it 'does not grant administrative groups with an incorrect password' do
          post user_invitation_path, params: acl_invite_params(copy_form_id: admin_user.id, confirmation_password: 'wrong')

          expect(invited_user).to be_nil
          expect(flash[:error]).to eq('User not updated. Incorrect password')
        end

        it 'shows the refusal on the confirm page only' do
          post user_invitation_path, params: acl_invite_params(copy_form_id: admin_user.id, confirmation_password: 'wrong')
          expect(response.body).to include('User not updated. Incorrect password')

          get new_user_invitation_path
          expect(response.body).not_to include('User not updated. Incorrect password')
        end

        it 'grants administrative groups once the password is confirmed' do
          post user_invitation_path, params: acl_invite_params(copy_form_id: admin_user.id, confirmation_password: password)

          expect(invited_user.user_groups).to include(admin_group)
        end

        describe 'submitting an administrative legacy role' do
          def role_invite_params(**overrides)
            invite_params.deep_merge(user: { permission_context: 'role_based', user_group_ids: [''], legacy_role_ids: ['', admin_role.id] }.merge(overrides))
          end

          it 'asks for the password' do
            post confirm_users_invitations_path, params: role_invite_params

            expect(response).to render_template(:confirm)
            expect(invited_user).to be_nil
          end

          it 'creates no account with an incorrect password' do
            post user_invitation_path, params: role_invite_params(confirmation_password: 'wrong')

            expect(flash[:error]).to eq('User not updated. Incorrect password')
            expect(invited_user).to be_nil
          end

          it 'grants the role with the correct password' do
            post user_invitation_path, params: role_invite_params(confirmation_password: password)

            expect(invited_user.permission_context).to eq('role_based')
            expect(invited_user.legacy_roles).to contain_exactly(admin_role)
          end

          it 'asks for the password when a pending account does not hold the role' do
            pending = User.invite!(invite_params[:user].merge(permission_context: 'role_based')) { |user| user.skip_invitation = true }

            post confirm_users_invitations_path, params: role_invite_params

            expect(response).to render_template(:confirm)
            expect(User.find(pending.id).legacy_roles).to be_empty
          end
        end

        it 'changes nothing on an account that has already joined' do
          joined = create(:acl_user, email: 'john.doe@example.com')
          basic_group.add(joined)
          other_group = create(:user_group)

          post user_invitation_path, params: acl_invite_params(permission_context: 'role_based', user_group_ids: [other_group.id])

          expect(response).to render_template(:new)
          expect(User.find(joined.id).permission_context).to eq('acls')
          expect(User.find(joined.id).user_groups).to contain_exactly(basic_group)
        end

        describe 'while impersonating' do
          let(:impersonated_password) { Digest::SHA256.hexdigest('target-password-0000') }
          let(:impersonated) { create(:acl_user, password: impersonated_password, password_confirmation: impersonated_password) }

          before do
            setup_access_control(admin_user, create(:role, can_impersonate_users: true), no_data_source_collection)
            setup_access_control(impersonated, create(:role, can_edit_users: true), no_data_source_collection)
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
            post user_invitation_path, params: acl_invite_params(user_group_ids: [admin_group.id], confirmation_password: impersonated_password)

            expect(response).to render_template(:confirm)
            expect(invited_user).to be_nil
          end

          it 'accepts the signed-in admin\'s password' do
            post user_invitation_path, params: acl_invite_params(user_group_ids: [admin_group.id], confirmation_password: password)

            expect(invited_user.user_groups).to contain_exactly(admin_group)
          end

          it 'asks a local admin for the password when the impersonated user signs in externally' do
            sign_in_externally(impersonated)

            post user_invitation_path, params: acl_invite_params(user_group_ids: [admin_group.id])

            expect(response).to render_template(:confirm)
            expect(password_field).to be_present
            expect(invited_user).to be_nil
          end

          it 'asks an externally signed-in admin for no password when the impersonated user is local' do
            sign_in_externally(admin_user)

            post confirm_users_invitations_path, params: acl_invite_params(user_group_ids: [admin_group.id])
            expect(response).to render_template(:confirm)
            expect(password_field).to be_nil

            post user_invitation_path, params: acl_invite_params(user_group_ids: [admin_group.id])
            expect(invited_user.user_groups).to contain_exactly(admin_group)
          end
        end

        describe 'an existing account that stores roles' do
          def pending_user(context)
            User.invite!(invite_params[:user].merge(permission_context: context)) { |u| u.skip_invitation = true }
          end

          def reinvite(path = confirm_users_invitations_path, **user_overrides)
            post path, params: invite_params.deep_merge(user: user_overrides)
          end

          def expect_refused(user, context:)
            expect(response).to render_template(:confirm)
            expect(User.find(user.id).permission_context).to eq(context)
            expect(User.find(user.id).can_edit_users?).to be(false)
          end

          let(:account) { pending_user('acls').tap { |user| user.legacy_roles << admin_role } }
          let(:group_member) { pending_user('role_based').tap { |user| admin_group.add(user) } }

          it 'asks for the password when switching to role-based with the stored administrative role, as the form submits' do
            account
            reinvite(permission_context: 'role_based', user_group_ids: [''])

            expect_refused(account, context: 'acls')
          end

          it 'refuses the stored administrative role with an incorrect password' do
            account
            reinvite(user_invitation_path, permission_context: 'role_based', user_group_ids: [''], confirmation_password: 'wrong')

            expect(flash[:error]).to eq('User not updated. Incorrect password')
            expect_refused(account, context: 'acls')
          end

          it 'asks for the password when the context is neither acls nor role-based' do
            account
            reinvite(permission_context: 'other', user_group_ids: [''])

            expect_refused(account, context: 'acls')
          end

          it 'asks for the password when switching to acls with a stored administrative group' do
            group_member
            reinvite(permission_context: 'acls')

            expect_refused(group_member, context: 'role_based')
          end

          [
            ['an email with different case and spaces', ' John.Doe@Example.com '],
            ['the exact email', 'john.doe@example.com'],
          ].each do |label, email|
            it "asks for the password for a deleted account matched by #{label}" do
              deleted = pending_user('role_based').tap { |user| user.legacy_roles << admin_role }
              deleted.update_columns(deleted_at: Time.current)

              expect { reinvite(email: email) }.not_to(change { User.with_deleted.count })

              expect(response).to render_template(:confirm)
              expect(User.only_deleted.find_by(id: deleted.id)).to be_present
            end
          end

          it 'restores the deleted account with the correct password' do
            deleted = pending_user('role_based').tap { |user| user.legacy_roles << admin_role }
            deleted.update_columns(deleted_at: Time.current)

            reinvite(user_invitation_path, permission_context: 'role_based', confirmation_password: password)

            expect(User.with_deleted.where(email: 'john.doe@example.com').pluck(:id, :deleted_at)).to eq([[deleted.id, nil]])
            expect(User.find(deleted.id).legacy_roles).to contain_exactly(admin_role)
          end

          it 'checks the live account when a deleted one has the same email' do
            deleted = pending_user('acls')
            deleted.update_columns(deleted_at: Time.current)
            live = pending_user('acls').tap { |user| user.legacy_roles << admin_role }

            reinvite(permission_context: 'role_based', user_group_ids: [''])

            expect_refused(live, context: 'acls')
            expect(User.only_deleted.find_by(id: deleted.id)).to eq(deleted)
          end

          it 'grants the stored administrative role with the correct password' do
            account
            reinvite(user_invitation_path, permission_context: 'role_based', user_group_ids: [''], confirmation_password: password)

            reloaded = User.find(account.id)
            expect(reloaded.permission_context).to eq('role_based')
            expect(reloaded.legacy_roles).to include(admin_role)
            expect(reloaded.can_edit_users?).to be(true)
          end

          it 'grants the stored administrative group with the correct password' do
            group_member
            reinvite(user_invitation_path, permission_context: 'acls', confirmation_password: password)

            reloaded = User.find(group_member.id)
            expect(reloaded.permission_context).to eq('acls')
            expect(reloaded.user_groups).to include(admin_group)
            expect(reloaded.can_edit_users?).to be(true)
          end

          it 'needs no password when the submitted role list clears the stored roles' do
            account
            reinvite(permission_context: 'role_based', user_group_ids: [''], legacy_role_ids: [''])

            expect(response).to redirect_to(edit_admin_user_path(account))
            reloaded = User.find(account.id)
            expect(reloaded.permission_context).to eq('role_based')
            expect(reloaded.legacy_roles).to be_empty
            expect(reloaded.can_edit_users?).to be(false)
          end

          it 'needs no password when the stored role is already in effect' do
            in_effect = pending_user('role_based').tap { |user| user.legacy_roles << admin_role }
            reinvite(permission_context: 'role_based')

            expect(response).to redirect_to(edit_admin_user_path(in_effect))
            expect(User.find(in_effect.id).legacy_roles).to include(admin_role)
          end
        end
      end
    end
  end

  describe 'accepting or removing an invitation' do
    let!(:invited_user) do
      invitee_attributes = {
        first_name: 'Jane',
        last_name: 'Invitee',
        email: 'jane.invitee@example.com',
        agency_id: agency.id,
      }
      User.invite!(invitee_attributes) { |user| user.skip_invitation = true }
    end
    let(:invitation_token) { invited_user.raw_invitation_token }
    let(:new_password) { 'correct-horse-battery-staple-42' }
    let(:accept_params) do
      {
        user: {
          invitation_token: invitation_token,
          password: new_password,
          password_confirmation: new_password,
        },
      }
    end

    context 'when not signed in' do
      it 'renders GET /users/invitation/accept with a valid token' do
        get accept_user_invitation_path(invitation_token: invitation_token)

        expect(response).to have_http_status(:ok)
      end

      it 'redirects GET /users/invitation/accept with an invalid token' do
        get accept_user_invitation_path(invitation_token: 'not-a-token')

        expect(response).to have_http_status(:redirect)
      end

      it 'accepts through PUT /users/invitation with a valid token' do
        put user_invitation_path, params: accept_params

        expect(invited_user.reload.invitation_accepted_at).to be_present
      end

      it 'does not accept through PUT /users/invitation with an invalid token' do
        accept_params[:user][:invitation_token] = 'not-a-token'

        put user_invitation_path, params: accept_params

        expect(invited_user.reload.invitation_accepted_at).to be_nil
      end

      it 'removes through GET /users/invitation/remove with a valid token' do
        get remove_user_invitation_path(invitation_token: invitation_token)

        expect(User.exists?(invited_user.id)).to be(false)
      end

      it 'does not remove through GET /users/invitation/remove with an invalid token' do
        get remove_user_invitation_path(invitation_token: 'not-a-token')

        expect(User.exists?(invited_user.id)).to be(true)
      end
    end

    # require_no_authentication turns away a signed-in user, so one account can't act on another's
    # invitation
    context 'when signed in' do
      let(:user) { create(:acl_user) }

      before { sign_in user }

      it 'redirects GET /users/invitation/accept' do
        get accept_user_invitation_path(invitation_token: invitation_token)

        expect(response).to have_http_status(:redirect)
      end

      it 'does not accept through PUT /users/invitation' do
        put user_invitation_path, params: accept_params

        expect(invited_user.reload.invitation_accepted_at).to be_nil
      end

      it 'does not remove through GET /users/invitation/remove' do
        get remove_user_invitation_path(invitation_token: invitation_token)

        expect(User.exists?(invited_user.id)).to be(true)
      end
    end
  end
end
