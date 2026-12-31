###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Admin::UserGroupsController, type: :request do
  let(:admin) { create(:user) }
  let!(:zebra) { create(:user_group, name: 'Sortable Zebra', created_at: 3.days.ago, updated_at: 1.day.ago) }
  let!(:mango) { create(:user_group, name: 'Sortable Mango', created_at: 2.days.ago, updated_at: 3.days.ago) }
  let!(:apple) { create(:user_group, name: 'Sortable Apple', created_at: 4.days.ago, updated_at: 2.days.ago) }

  def page
    Nokogiri::HTML(response.body)
  end

  def listed_groups
    page.css('table tbody tr td:first-child').map { |td| td.text.squish }.grep(/\ASortable/)
  end

  def sort_link_params
    page.css('.dropdown-menu a.dropdown-item').to_h do |link|
      [link.text.squish, Rack::Utils.parse_nested_query(URI.parse(link['href']).query)]
    end
  end

  context 'as a user who can edit users' do
    before do
      admin.legacy_roles << create(:admin_role)
      sign_in admin
    end

    it 'lists groups by name by default' do
      get admin_user_groups_path

      expect(listed_groups).to eq(['Sortable Apple', 'Sortable Mango', 'Sortable Zebra'])
      expect(page.css('.dropdown-item.active').map { |link| link.text.squish }).to eq(['Name'])
    end

    it 'lists the newest group first when sorted by recently added' do
      get admin_user_groups_path(sort: 'recently_added')

      expect(listed_groups).to eq(['Sortable Mango', 'Sortable Zebra', 'Sortable Apple'])
      expect(page.css('.dropdown-item.active').map { |link| link.text.squish }).to eq(['Recently Added'])
    end

    it 'lists the latest changed group first when sorted by recently changed' do
      get admin_user_groups_path(sort: 'recently_changed')

      expect(listed_groups).to eq(['Sortable Zebra', 'Sortable Apple', 'Sortable Mango'])
    end

    [{ sort: 'created_at' }, { sort: ['recently_added'] }].each do |params|
      it "lists groups by name when given #{params}" do
        get admin_user_groups_path(params)

        expect(listed_groups).to eq(['Sortable Apple', 'Sortable Mango', 'Sortable Zebra'])
      end
    end

    it 'keeps the search term in the sort links and returns to the first page' do
      get admin_user_groups_path(q: 'Sortable', page: 1)

      expect(sort_link_params).to eq(
        'Name' => { 'q' => 'Sortable', 'sort' => 'name' },
        'Recently Added' => { 'q' => 'Sortable', 'sort' => 'recently_added' },
        'Recently Changed' => { 'q' => 'Sortable', 'sort' => 'recently_changed' },
      )
    end

    it 'submits the current sort with a search and applies both' do
      create(:user_group, name: 'Sortable Other Mango', created_at: 1.day.ago)

      get admin_user_groups_path(q: 'Mango', sort: 'recently_added')

      expect(listed_groups).to eq(['Sortable Other Mango', 'Sortable Mango'])
      expect(page.at_css('form:has(input[name="q"]) input[type="hidden"][name="sort"]')['value']).to eq('recently_added')
    end

    it 'leaves system and source-backed groups out of every sort' do
      create(:user_group, name: 'Sortable System', system: true)
      create(:user_group, name: 'Sortable Sourced', source: create(:user))

      UserGroupSorting::SORT_OPTIONS.each_key do |sort|
        get admin_user_groups_path(sort: sort)

        expect(listed_groups).to contain_exactly('Sortable Apple', 'Sortable Mango', 'Sortable Zebra')
      end
    end

    it 'keeps sort links on this site and drops unrelated params' do
      get admin_user_groups_path, params: { q: 'Sortable', host: 'other.example', protocol: 'ftp' }

      expect(page.css('.dropdown-menu a.dropdown-item').map { |link| link['href'] }).to contain_exactly(
        start_with("#{admin_user_groups_path}?"),
        start_with("#{admin_user_groups_path}?"),
        start_with("#{admin_user_groups_path}?"),
      )
    end

    it 'shows markup in the search term as text' do
      term = '"><b id="from-search">x</b>'

      get admin_user_groups_path, params: { q: term }

      expect(page.at_css('input[name="q"]')['value']).to eq(term)
      expect(page.css('#from-search')).to be_empty
    end

    it 'lists active users by last name then first name on the edit form' do
      create(:user, first_name: 'Aaron', last_name: 'Pickerzed')
      create(:user, first_name: 'Inactive', last_name: 'Pickerable', active: false)
      create(:user, first_name: 'Zoe', last_name: 'Pickerable')
      create(:user, first_name: 'Mia', last_name: 'Pickerable')

      get edit_admin_user_group_path(apple)

      names = page.css('select[name="user_group[user_ids][]"] option').map { |option| option.text.squish }
      expect(names.grep(/Picker/)).to eq(['Mia Pickerable', 'Zoe Pickerable', 'Aaron Pickerzed'])
    end

    describe 'membership' do
      let!(:member) { create(:user) }
      let!(:active_user) { create(:user) }
      let!(:inactive_user) { create(:user, active: false) }

      before { apple.add(member) }

      def update_members(group, user_ids)
        patch admin_user_group_path(group), params: { user_group: { name: group.name, user_ids: user_ids } }
      end

      it 'adds only active, non-system users to an existing group' do
        update_members(apple, ['', member.id, active_user.id, inactive_user.id, User.system_user.id])

        expect(apple.reload.users).to contain_exactly(member, active_user)
      end

      it 'adds only active, non-system users to a new group' do
        post admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: ['', active_user.id, inactive_user.id, User.system_user.id] } }

        expect(UserGroup.find_by!(name: 'New Group').users).to contain_exactly(active_user)
      end

      it 'keeps inactive members when the form is saved as rendered' do
        apple.add(inactive_user)
        get edit_admin_user_group_path(apple)
        options = page.css('select[name="user_group[user_ids][]"] option[selected]')
        selected = options.map { |option| option['value'] }
        expect(options.map { |option| option.text.strip }).to include(a_string_ending_with('(inactive)')).once

        update_members(apple, ['', *selected])

        expect(apple.reload.users).to contain_exactly(member, inactive_user)
      end

      it 'removes members that are no longer selected' do
        apple.add(inactive_user)

        update_members(apple, ['', member.id])

        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'leaves members alone when user_ids is not a list' do
        patch admin_user_group_path(apple), params: { user_group: { name: 'Renamed', user_ids: active_user.id.to_s } }
        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to contain_exactly(member)

        post admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: active_user.id.to_s } }
        expect(UserGroup.find_by!(name: 'New Group').users).to be_empty
      end

      it 'changes no membership when saving the group fails' do
        allow_any_instance_of(UserGroup).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)

        update_members(apple, ['', active_user.id])

        expect(response).to have_http_status(:unprocessable_content)
        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'clears cached permissions after the membership change is committed' do
        connection = ApplicationRecord.connection
        transactions_at_clear = []
        allow(User).to receive(:clear_cached_permissions).and_wrap_original do |clear|
          transactions_at_clear << connection.open_transactions
          clear.call
        end
        transactions_before_request = connection.open_transactions

        update_members(apple, ['', active_user.id])

        expect(apple.reload.users).to contain_exactly(active_user)
        expect(transactions_at_clear.last).to eq(transactions_before_request)
      end

      it 'changes only the name when no users are submitted' do
        patch admin_user_group_path(apple), params: { user_group: { name: 'Renamed' } }

        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to contain_exactly(member)
      end
    end

    describe 'a group that grants an administrative role' do
      let(:password) { Digest::SHA256.hexdigest('abcd1234abcd1234') }
      let!(:member) { create(:user) }
      let!(:new_user) { create(:user) }

      before do
        apple.add(member)
        create(:access_control, user_group: apple, role: create(:role, name: 'Granted Admin', can_edit_users: true), collection: create(:collection))
      end

      def update_group(user_ids:, name: apple.name, **extra)
        patch admin_user_group_path(apple), params: { user_group: { name: name, user_ids: ['', *user_ids], **extra } }
      end

      [{}, { confirmation_password: 'wrong' }].each do |extra|
        it "changes nothing when users are added with #{extra.presence || 'no password'}", :devise_only do
          update_group(user_ids: [member.id, new_user.id], name: 'Renamed', **extra)

          expect(response).to have_http_status(:unprocessable_content)
          expect(apple.reload.name).to eq('Sortable Apple')
          expect(apple.users).to contain_exactly(member)
          selected = page.css('select[name="user_group[user_ids][]"] option[selected]').map { |option| option['value'].to_i }
          expect(selected).to contain_exactly(member.id, new_user.id)
          expect(page.at_css('input[type="password"][name="user_group[confirmation_password]"]')).to be_present
        end
      end

      it 'asks for the password when a previously removed member is added again', :devise_only do
        apple.add(new_user)
        apple.remove(new_user)

        update_group(user_ids: [member.id, new_user.id])

        expect(response).to have_http_status(:unprocessable_content)
        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'asks for the password when an ordinary role comes before the administrative one and a member is swapped', :devise_only do
        mango.add(member)
        [{ can_view_clients: true }, { can_impersonate_users: true }].each do |permissions|
          create(:access_control, user_group: mango, role: create(:role, **permissions), collection: create(:collection))
        end

        patch admin_user_group_path(mango), params: { user_group: { name: mango.name, user_ids: ['', new_user.id] } }

        expect(response).to have_http_status(:unprocessable_content)
        expect(mango.reload.users).to contain_exactly(member)
      end

      it 'asks for the password when the access control\'s collection has been deleted', :devise_only do
        apple.access_controls.each { |access_control| access_control.collection.destroy }

        update_group(user_ids: [member.id, new_user.id])

        expect(response).to have_http_status(:unprocessable_content)
        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'adds only the users the password check covered', :devise_only do
        late_active = create(:user, active: false)
        activated = false
        # An existence check on an unloaded list of users matches this query, so the user turns active between the
        # check and the save. With a loaded list, the first match is the activity log's user lookup after the save.
        subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
          next if activated || !payload[:sql].include?('"users"') || !payload[:sql].include?('LIMIT')

          activated = true
          User.where(id: late_active.id).update_all(active: true)
        end

        begin
          update_group(user_ids: [member.id, late_active.id])
        ensure
          ActiveSupport::Notifications.unsubscribe(subscriber)
        end

        expect(response).to redirect_to(edit_admin_user_group_path(apple))
        expect(activated).to be(true)
        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'renames the group and keeps its members without a password when no user is added' do
        update_group(user_ids: [member.id], name: 'Renamed')

        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to contain_exactly(member)
      end

      it 'keeps the typed name in the form and the saved name in the heading when refused', :devise_only do
        update_group(user_ids: [member.id, new_user.id], name: 'Renamed')

        expect(page.at_css('input[name="user_group[name]"]')['value']).to eq('Renamed')
        expect(page.at_css('h1').text.squish).to eq('Edit User Group Sortable Apple')
      end

      it 'does not repeat a refused password in the page', :devise_only do
        typed = 'typed-distinctive-value'

        update_group(user_ids: [member.id, new_user.id], confirmation_password: typed)

        expect(page.at_css('input[type="password"][name="user_group[confirmation_password]"]')['value']).to be_nil
        expect(response.body).not_to include(typed)
      end

      it 'adds users with the correct password', :devise_only do
        update_group(user_ids: [member.id, new_user.id], confirmation_password: password)

        expect(apple.reload.users).to contain_exactly(member, new_user)
      end

      it 'renames the group and removes users without a password' do
        update_group(user_ids: [], name: 'Renamed')

        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to be_empty
      end

      it 'adds users without a password when sign-in is external', :jwt_only do
        update_group(user_ids: [member.id, new_user.id])

        expect(apple.reload.users).to contain_exactly(member, new_user)
      end

      it 'logs a refused password without its value and logs nothing for a missing one', :devise_only do
        allow(Rails.logger).to receive(:warn).and_call_original

        update_group(user_ids: [member.id, new_user.id])
        expect(Rails.logger).not_to have_received(:warn).with(a_string_including('password confirmation failed'))

        update_group(user_ids: [member.id, new_user.id], confirmation_password: 'typed-distinctive-value')
        expect(Rails.logger).to have_received(:warn).with(a_string_including('password confirmation failed', admin.id.to_s, apple.id.to_s)).once
        expect(Rails.logger).not_to have_received(:warn).with(a_string_including('typed-distinctive-value'))
      end

      it 'opens and accepts new users without a password when the only role was deleted' do
        apple.access_controls.each { |access_control| access_control.role.destroy }

        get edit_admin_user_group_path(apple)
        expect(response).to have_http_status(:ok)
        expect(page.at_css('input[type="password"]')).to be_nil

        update_group(user_ids: [member.id, new_user.id])
        expect(apple.reload.users).to contain_exactly(member, new_user)
      end

      context 'while impersonating', :devise_only do
        let(:target_password) { Digest::SHA256.hexdigest('target-password-0000') }
        let(:target) { create(:user, password: target_password, password_confirmation: target_password) }

        before do
          admin.legacy_roles << create(:admin_role, can_impersonate_users: true)
          target.legacy_roles << create(:admin_role)
          post impersonate_admin_user_path(admin, become_id: target.id)
          expect(session[:impersonated_user_id]).to eq(target.id)
        end

        it 'refuses the impersonated user\'s password' do
          update_group(user_ids: [member.id, new_user.id], confirmation_password: target_password)

          expect(response).to have_http_status(:unprocessable_content)
          expect(apple.reload.users).to contain_exactly(member)
        end

        it 'logs a refused password against the signed-in admin' do
          allow(Rails.logger).to receive(:warn).and_call_original

          update_group(user_ids: [member.id, new_user.id], confirmation_password: target_password)

          expect(Rails.logger).to have_received(:warn).with(a_string_including("user_id=#{admin.id} controller=")).once
        end

        it 'accepts the signed-in admin\'s password' do
          update_group(user_ids: [member.id, new_user.id], confirmation_password: password)

          expect(apple.reload.users).to contain_exactly(member, new_user)
        end

        context 'when the impersonated user signs in through an external provider' do
          before do
            create(:oauth_identity, user: target)
            allow(ENV).to receive(:[]).and_call_original
            allow(ENV).to receive(:[]).with('OKTA_DOMAIN').and_return('idp.example.test')
          end

          it 'shows the password field for the signed-in admin' do
            get edit_admin_user_group_path(apple)

            expect(page.at_css('input[type="password"][name="user_group[confirmation_password]"]')).to be_present
          end
        end
      end
    end

    it 'adds users to a group with no administrative role without a password' do
      new_user = create(:user)
      create(:access_control, user_group: apple, role: create(:role, can_view_clients: true), collection: create(:collection))

      patch admin_user_group_path(apple), params: { user_group: { name: apple.name, user_ids: ['', new_user.id] } }

      expect(apple.reload.users).to contain_exactly(new_user)
    end

    describe 'groups the list leaves out' do
      let!(:system_group) { create(:user_group, name: 'System', system: true) }
      let!(:sourced_group) { create(:user_group, name: 'Sourced', source: create(:user)) }

      it 'does not open, change, or delete them' do
        [system_group, sourced_group].each do |group|
          sign_in admin
          get edit_admin_user_group_path(group)
          expect(response).to have_http_status(:not_found)

          sign_in admin
          patch admin_user_group_path(group), params: { user_group: { name: 'Renamed', user_ids: ['', create(:user).id] } }
          expect(response).to have_http_status(:not_found)

          sign_in admin
          delete admin_user_group_path(group)
          expect(response).to have_http_status(:not_found)
        end

        expect(UserGroup.where(id: [system_group.id, sourced_group.id]).pluck(:name)).to contain_exactly('System', 'Sourced')
        expect(UserGroupMember.where(user_group_id: [system_group.id, sourced_group.id])).to be_empty
      end

      it 'shows system and source-backed groups on the user edit page as text and links an ordinary group' do
        viewed = create(:acl_user)
        [system_group, sourced_group, apple].each do |group|
          group.add(viewed)
          create(:access_control, user_group: group, role: create(:role, can_view_clients: true), collection: create(:collection))
        end

        get edit_admin_user_path(viewed)

        cell = ->(name) { page.css('table td:first-child').find { |td| td.text.squish == name } }
        expect(cell.call('System').at_css('a')).to be_nil
        expect(cell.call('Sourced').at_css('a')).to be_nil
        expect(cell.call('Sortable Apple').at_css('a')['href']).to eq(edit_admin_user_group_path(apple))
      end
    end

    it 'does not delete a group that has members' do
      apple.add(create(:user))

      delete admin_user_group_path(apple)

      expect(UserGroup.find_by(id: apple.id)).to eq(apple)
      expect(flash[:alert]).to eq('Remove all users before deleting this group')
    end

    it 'deletes a group with no members' do
      delete admin_user_group_path(apple)

      expect(UserGroup.find_by(id: apple.id)).to be_nil
    end
  end

  context 'as a user whose role cannot edit users' do
    before do
      admin.legacy_roles << create(:role, can_view_clients: true)
      sign_in admin
    end

    it 'does not list groups' do
      get admin_user_groups_path(sort: 'recently_added')

      expect(response).to redirect_to(root_path)
    end

    {
      'new' => -> { get new_admin_user_group_path },
      'create' => -> { post admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: ['', admin.id] } } },
      'edit' => -> { get edit_admin_user_group_path(apple) },
      'update' => -> { patch admin_user_group_path(apple), params: { user_group: { name: 'Renamed', user_ids: ['', admin.id] } } },
      'destroy' => -> { delete admin_user_group_path(apple) },
    }.each do |action, send_request|
      it "refuses #{action} and changes nothing" do
        expect { instance_exec(&send_request) }.
          not_to(change { [UserGroup.order(:id).pluck(:id, :name), UserGroupMember.count] })

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to include('Sorry you are not authorized to do that')
      end
    end
  end
end
