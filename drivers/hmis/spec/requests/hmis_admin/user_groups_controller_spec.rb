###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisAdmin::UserGroupsController, type: :request do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:admin) { create(:acl_user) }
  let!(:zebra) { create(:hmis_user_group, name: 'Sortable Zebra', created_at: 3.days.ago, updated_at: 1.day.ago) }
  let!(:mango) { create(:hmis_user_group, name: 'Sortable Mango', created_at: 2.days.ago, updated_at: 3.days.ago) }
  let!(:apple) { create(:hmis_user_group, name: 'Sortable Apple', created_at: 4.days.ago, updated_at: 2.days.ago) }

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

  context 'as an HMIS administrator' do
    before do
      create_access_control(Hmis::User.find(admin.id), [])
      sign_in admin
    end

    it 'lists groups by name by default' do
      get hmis_admin_user_groups_path

      expect(listed_groups).to eq(['Sortable Apple', 'Sortable Mango', 'Sortable Zebra'])
      expect(page.css('.dropdown-item.active').map { |link| link.text.squish }).to eq(['Name'])
    end

    it 'lists the newest group first when sorted by recently added' do
      get hmis_admin_user_groups_path(sort: 'recently_added')

      expect(listed_groups).to eq(['Sortable Mango', 'Sortable Zebra', 'Sortable Apple'])
      expect(page.css('.dropdown-item.active').map { |link| link.text.squish }).to eq(['Recently Added'])
    end

    it 'lists the latest changed group first when sorted by recently changed' do
      get hmis_admin_user_groups_path(sort: 'recently_changed')

      expect(listed_groups).to eq(['Sortable Zebra', 'Sortable Apple', 'Sortable Mango'])
    end

    [{ sort: 'created_at' }, { sort: ['recently_added'] }].each do |params|
      it "lists groups by name when given #{params}" do
        get hmis_admin_user_groups_path(params)

        expect(listed_groups).to eq(['Sortable Apple', 'Sortable Mango', 'Sortable Zebra'])
      end
    end

    it 'keeps the search term in the sort links and returns to the first page' do
      get hmis_admin_user_groups_path(q: 'Sortable', page: 1)

      expect(sort_link_params).to eq(
        'Name' => { 'q' => 'Sortable', 'sort' => 'name' },
        'Recently Added' => { 'q' => 'Sortable', 'sort' => 'recently_added' },
        'Recently Changed' => { 'q' => 'Sortable', 'sort' => 'recently_changed' },
      )
    end

    it 'submits the current sort with a search and applies both' do
      create(:hmis_user_group, name: 'Sortable Other Mango', created_at: 1.day.ago)

      get hmis_admin_user_groups_path(q: 'Mango', sort: 'recently_added')

      expect(listed_groups).to eq(['Sortable Other Mango', 'Sortable Mango'])
      expect(page.at_css('form:has(input[name="q"]) input[type="hidden"][name="sort"]')['value']).to eq('recently_added')
    end

    it 'keeps sort links on this site and drops unrelated params' do
      get hmis_admin_user_groups_path, params: { q: 'Sortable', host: 'other.example', protocol: 'ftp' }

      expect(page.css('.dropdown-menu a.dropdown-item').map { |link| link['href'] }).to contain_exactly(
        start_with("#{hmis_admin_user_groups_path}?"),
        start_with("#{hmis_admin_user_groups_path}?"),
        start_with("#{hmis_admin_user_groups_path}?"),
      )
    end

    it 'shows markup in the search term as text' do
      term = '"><b id="from-search">x</b>'

      get hmis_admin_user_groups_path, params: { q: term }

      expect(page.at_css('input[name="q"]')['value']).to eq(term)
      expect(page.css('#from-search')).to be_empty
    end

    it 'lists active users by last name then first name on the edit form' do
      create(:user, first_name: 'Aaron', last_name: 'Pickerzed')
      create(:user, first_name: 'Inactive', last_name: 'Pickerable', active: false)
      create(:user, first_name: 'Zoe', last_name: 'Pickerable')
      create(:user, first_name: 'Mia', last_name: 'Pickerable')

      get edit_hmis_admin_user_group_path(apple)

      names = page.css('select[name="user_group[user_ids][]"] option').map { |option| option.text.squish }
      expect(names.grep(/Picker/)).to eq(['Mia Pickerable', 'Zoe Pickerable', 'Aaron Pickerzed'])
    end

    describe 'membership' do
      let!(:member) { Hmis::User.find(create(:user).id) }
      let!(:active_user) { Hmis::User.find(create(:user).id) }
      let!(:inactive_user) { Hmis::User.find(create(:user, active: false).id) }

      before { apple.add(member) }

      def update_members(group, user_ids)
        patch hmis_admin_user_group_path(group), params: { user_group: { name: group.name, user_ids: user_ids } }
      end

      it 'adds only active, non-system users to an existing group' do
        update_members(apple, ['', member.id, active_user.id, inactive_user.id, User.system_user.id])

        expect(apple.reload.users).to contain_exactly(member, active_user)
      end

      it 'adds only active, non-system users to a new group' do
        post hmis_admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: ['', active_user.id, inactive_user.id, User.system_user.id] } }

        expect(Hmis::UserGroup.find_by!(name: 'New Group').users).to contain_exactly(active_user)
      end

      it 'keeps inactive members when the form is saved as rendered' do
        apple.add(inactive_user)
        get edit_hmis_admin_user_group_path(apple)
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

      it 'removes the last member when no users are selected' do
        update_members(apple, [''])

        expect(apple.reload.users).to be_empty
      end

      it 'records a version for each member added and removed' do
        removed = nil
        PaperTrailHelper.with_paper_trail do
          mango.add(member)
          removed = mango.user_group_members.sole
          update_members(mango, ['', active_user.id])
        end

        added = mango.user_group_members.reload.sole
        expect(added.user_id).to eq(active_user.id)
        expect(added.versions.map(&:event)).to eq(['create'])
        expect(Hmis::UserGroupMember.only_deleted.find_by(id: removed.id)).to eq(removed)
        expect(removed.versions.reload.map(&:event)).to eq(['create', 'destroy'])
      end

      it 'leaves members alone when user_ids is not a list' do
        patch hmis_admin_user_group_path(apple), params: { user_group: { name: 'Renamed', user_ids: active_user.id.to_s } }
        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to contain_exactly(member)

        post hmis_admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: active_user.id.to_s } }
        expect(Hmis::UserGroup.find_by!(name: 'New Group').users).to be_empty
      end

      it 'changes no membership when saving the group fails' do
        allow_any_instance_of(Hmis::UserGroup).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)

        update_members(apple, ['', active_user.id])

        expect(response).to have_http_status(:unprocessable_content)
        expect(apple.reload.users).to contain_exactly(member)
      end

      it 'changes only the name when no users are submitted' do
        patch hmis_admin_user_group_path(apple), params: { user_group: { name: 'Renamed' } }

        expect(apple.reload.name).to eq('Renamed')
        expect(apple.users).to contain_exactly(member)
      end

      [:post, :delete].each do |verb|
        it "changes membership only through the group form, not on #{verb.to_s.upcase}" do
          user = create(:user)
          path = "/hmis_admin/user_groups/#{apple.id}/users"
          path += "/#{member.id}" unless verb == :post

          public_send(verb, path, params: { user_members: { user_ids: [user.id] } })

          expect(response).to have_http_status(:not_found)
          expect(apple.reload.users).to contain_exactly(member)
        end
      end
    end

    it 'does not delete a group that has members' do
      apple.add(create(:user))

      delete hmis_admin_user_group_path(apple)

      expect(Hmis::UserGroup.find_by(id: apple.id)).to eq(apple)
      expect(flash[:alert]).to eq('Remove all users before deleting this group')
    end

    it 'deletes a group with no members' do
      delete hmis_admin_user_group_path(apple)

      expect(Hmis::UserGroup.find_by(id: apple.id)).to be_nil
    end
  end

  context 'as an HMIS user who is not an administrator' do
    before do
      create_access_control(Hmis::User.find(admin.id), [], without_permission: :can_administer_hmis)
      sign_in admin
    end

    it 'does not list groups' do
      get hmis_admin_user_groups_path(sort: 'recently_added')

      expect(response).to redirect_to(root_path)
    end

    {
      'create' => -> { post hmis_admin_user_groups_path, params: { user_group: { name: 'New Group', user_ids: ['', admin.id] } } },
      'update' => -> { patch hmis_admin_user_group_path(apple), params: { user_group: { name: 'Renamed', user_ids: ['', admin.id] } } },
      'destroy' => -> { delete hmis_admin_user_group_path(apple) },
    }.each do |action, send_request|
      it "refuses #{action} and changes nothing" do
        expect { instance_exec(&send_request) }.
          not_to(change { [Hmis::UserGroup.order(:id).pluck(:id, :name), Hmis::UserGroupMember.count] })

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to include('Sorry you are not authorized to do that')
      end
    end
  end
end
