###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Two requests need two database connections, so rows are committed here and deleted afterwards.
RSpec.describe 'Saving administrative roles one request at a time', :devise_only, type: :request do
  self.use_transactional_tests = false

  models = [UserGroupMember, AccessControl, UserGroup, Role, Collection, AccessGroup, Delayed::Job, ActivityLog, GrdaWarehouse::Config, LoginActivity, AccessGroupMember, User]

  around do |example|
    last_ids = models.index_with { |model| model.unscoped.maximum(:id) || 0 }
    example.run
  ensure
    models.each { |model| model.unscoped.where(id: (last_ids[model] + 1)..).delete_all }
    GrdaWarehouse::Config.invalidate_cache
  end

  let(:admin) { create(:acl_user) }
  let(:target) { create(:acl_user) }
  let(:collection) { create(:collection) }
  let(:ordinary_role) { create(:role, can_view_clients: true) }
  let(:administrative_role) { create(:role, can_edit_users: true) }
  let(:empty_group) { create(:user_group) }
  let(:access_control) { create(:access_control, role: ordinary_role, collection: collection, user_group: empty_group) }
  let(:session_cookies) do
    sign_in admin
    get admin_user_groups_path
    cookies.to_hash
  end

  before do
    setup_access_control(admin, create(:role, can_edit_users: true), collection)
    [target, access_control, administrative_role, session_cookies]
  end

  def request_in_thread(verb, path, params)
    session = ActionDispatch::Integration::Session.new(Rails.application)
    session_cookies.each { |name, value| session.cookies[name] = value }
    Thread.new do
      session.public_send(verb, path, params: params)
      session.response
    end
  end

  # Pauses the access control save after its password check, starts the other request, then releases both.
  # The other request is checked against the access control as saved by the first.
  def attach_role_while(verb, path, params)
    checked = Queue.new
    release = Queue.new
    allow_any_instance_of(AccessControl).to receive(:save).and_wrap_original do |save, *args|
      checked << true
      release.pop(timeout: 10)
      save.call(*args)
    end
    attaching = request_in_thread(:patch, admin_access_control_path(access_control), { access_control: { role_id: administrative_role.id } })
    expect(checked.pop(timeout: 10)).to be(true)
    other = request_in_thread(verb, path, params)
    other.join(0.5)
    release.close
    expect(attaching.value).to have_http_status(:found)
    other.value
  ensure
    release.close
    [attaching, other].compact.each(&:join)
  end

  # Joins every thread even when an earlier join raises, and stops any that are still running.
  def join_all(first, *rest)
    first&.join(15)
  ensure
    first&.kill if first&.alive?
    join_all(*rest) if rest.any?
  end

  # Holds the role grant lock on its own connection, sends the request, and yields its thread while the request is waiting.
  # The lock is released after the block, and the request's response is returned once it completes.
  def request_while_lock_held(verb, path, params)
    held = Queue.new
    release = Queue.new
    holder = Thread.new do
      ApplicationRecord.with_advisory_lock!(Admin::Concerns::AdminRoleGrantLock::ADMIN_ROLE_GRANT_LOCK_NAME, timeout_seconds: 5) do
        held << true
        release.pop(timeout: 20)
      end
    end
    requester = nil
    expect(held.pop(timeout: 10)).to be(true)
    requester = request_in_thread(verb, path, params)
    expect(requester.join(0.5)).to be_nil
    yield requester
    release << true
    expect(requester.join(15)).to eq(requester)
    requester.value
  ensure
    release << true
    join_all(holder, requester)
  end

  def administrative_member_ids
    UserGroupMember.where(user_group_id: AccessControl.where(role: administrative_role).select(:user_group_id)).pluck(:user_id)
  end

  it 'asks for the password when the group page adds a user' do
    response = attach_role_while(:patch, admin_user_group_path(empty_group), { user_group: { name: empty_group.name, user_ids: [target.id] } })

    expect(response).to have_http_status(:unprocessable_content)
    expect(administrative_member_ids).to be_empty
  end

  it 'asks for the password when the user edit page adds the group' do
    response = attach_role_while(:patch, admin_user_path(target), { user: { user_group_ids: [empty_group.id] } })

    expect(response.body).to include('Incorrect password')
    expect(administrative_member_ids).to be_empty
  end

  it 'asks for the password when the user confirm page adds the group' do
    response = attach_role_while(:post, confirm_admin_user_path(target), { user: { user_group_ids: [empty_group.id] } })

    expect(response.body).to include('confirmation_password')
    expect(administrative_member_ids).to be_empty
  end

  it 'asks for the password when the same access control moves to a group with members' do
    group_with_member = create(:user_group)
    group_with_member.add(target)

    response = attach_role_while(:patch, admin_access_control_path(access_control), { access_control: { user_group_id: group_with_member.id } })

    expect(response).to have_http_status(:unprocessable_content)
    expect(administrative_member_ids).to be_empty
  end

  it 'asks for the password when an invitation adds the group' do
    response = attach_role_while(
      :post,
      user_invitation_path,
      { user: { first_name: 'New', last_name: 'User', email: 'new-user@greenriver.com', agency_id: 1, permission_context: 'acls', user_group_ids: [empty_group.id], skip_invitation: 1 } },
    )

    expect(response.body).to include('Incorrect password')
    expect(administrative_member_ids).to be_empty
  end

  describe 'waiting for the lock' do
    it 'creates an access control only after the lock is released' do
      other_group = create(:user_group)
      params = { access_control: { role_id: ordinary_role.id, collection_id: collection.id, user_group_id: other_group.id } }

      response = request_while_lock_held(:post, admin_access_controls_path, params) do
        expect(AccessControl.where(user_group_id: other_group.id)).to be_empty
      end

      expect(response).to have_http_status(:found)
      expect(AccessControl.where(user_group_id: other_group.id).pluck(:role_id)).to eq([ordinary_role.id])
    end

    it 'creates the invited user only after the lock is released' do
      email = 'waiting-invitee@greenriver.com'
      params = { user: { first_name: 'New', last_name: 'User', email: email, agency_id: 1, permission_context: 'acls', skip_invitation: 1 } }

      response = request_while_lock_held(:post, confirm_users_invitations_path, params) do
        expect(User.where(email: email)).to be_empty
      end

      expect(response).to have_http_status(:found)
      expect(User.where(email: email).count).to eq(1)
    end

    it 'keeps a group that gains a member while its deletion waits for the lock' do
      response = request_while_lock_held(:delete, admin_user_group_path(empty_group), {}) do
        empty_group.add(target)
      end

      expect(response).to have_http_status(:found)
      expect(UserGroup.find_by(id: empty_group.id)).to eq(empty_group)
      expect(empty_group.reload.users).to contain_exactly(target)
    end

    it 'reactivates the user only after the lock is released' do
      inactive = create(:user, active: false)

      response = request_while_lock_held(:patch, reactivate_admin_inactive_user_path(inactive), {}) do
        expect(inactive.reload.active).to be(false)
      end

      expect(response).to have_http_status(:found)
      expect(inactive.reload.active).to be(true)
    end

    it 'changes nothing and asks the admin to try again when the lock is not released in time' do
      stub_const('Admin::Concerns::AdminRoleGrantLock::ADMIN_ROLE_GRANT_LOCK_TIMEOUT_SECONDS', 1)
      original_name = target.first_name

      response = request_while_lock_held(:post, confirm_admin_user_path(target), { user: { first_name: 'Renamed' } }) do |requester|
        expect(requester.join(10)).to eq(requester)
      end

      expect(response).to have_http_status(:conflict)
      expect(response.body).to include('Your changes were not saved')
      expect(target.reload.first_name).to eq(original_name)
    end
  end
end
