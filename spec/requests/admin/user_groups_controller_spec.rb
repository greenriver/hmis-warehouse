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
  end

  it 'does not list groups to a user whose role cannot edit users' do
    admin.legacy_roles << create(:role, can_view_clients: true)
    sign_in admin

    get admin_user_groups_path(sort: 'recently_added')

    expect(response).to redirect_to(root_path)
  end
end
