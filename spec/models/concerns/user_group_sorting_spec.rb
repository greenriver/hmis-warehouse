###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserGroupSorting, type: :model do
  shared_examples 'a sortable user group' do |group_factory|
    let(:user) { create(:user) }
    let!(:older) { create(group_factory, name: 'Zebra', created_at: 3.days.ago, updated_at: 3.days.ago) }
    let!(:newer) { create(group_factory, name: 'Mango', created_at: 2.days.ago, updated_at: 2.days.ago) }

    def sorted(option)
      described_model.where(id: [older.id, newer.id]).sort_by_option(option).to_a
    end

    let(:described_model) { older.class }

    it 'orders by name' do
      older.update_columns(name: 'Apple')

      expect(sorted('name')).to eq([older, newer])
    end

    it 'orders by newest created first' do
      older.update_columns(name: 'Apple', updated_at: 1.day.ago)

      expect(sorted('recently_added')).to eq([newer, older])
    end

    it 'orders by newest change first, including groups with no members' do
      older.update_columns(name: 'Apple')

      expect(sorted('recently_changed')).to eq([newer, older])
    end

    it 'counts renaming a group as a change' do
      older.update!(name: 'Zulu')

      expect(sorted('recently_changed')).to eq([older, newer])
    end

    it 'counts adding a user as a change' do
      older.add(user)

      expect(sorted('recently_changed')).to eq([older, newer])
    end

    it 'counts removing a user as a change' do
      older.add(user)
      older.user_group_members.update_all(created_at: 3.days.ago, updated_at: 3.days.ago)
      expect(sorted('recently_changed')).to eq([newer, older])

      older.remove(user)

      expect(sorted('recently_changed')).to eq([older, newer])
    end

    it "counts removing a group from the user's group list as a change" do
      older.add(user)
      older.user_group_members.update_all(created_at: 3.days.ago, updated_at: 3.days.ago)
      expect(sorted('recently_changed')).to eq([newer, older])

      older.users.find(user.id).update!(user_group_ids: [])

      expect(older.users.reload).to be_empty
      expect(sorted('recently_changed')).to eq([older, newer])
    end

    it 'counts adding back a removed user as a change' do
      older.add(user)
      older.remove(user)
      older.user_group_members.with_deleted.update_all(created_at: 3.days.ago, updated_at: 3.days.ago)
      expect(sorted('recently_changed')).to eq([newer, older])

      older.add(user)

      expect(sorted('recently_changed')).to eq([older, newer])
    end

    it 'uses the group timestamp when it is later than every membership change' do
      older.add(user)
      older.user_group_members.update_all(updated_at: 4.days.ago)
      older.update_columns(updated_at: 1.day.ago)

      expect(sorted('recently_changed')).to eq([older, newer])
    end

    ['recently_added', 'recently_changed'].each do |option|
      it "breaks #{option} ties by name" do
        time = 1.day.ago
        described_model.where(id: [older.id, newer.id]).update_all(created_at: time, updated_at: time)

        expect(sorted(option)).to eq([newer, older])
      end
    end

    it 'raises for an unknown option' do
      expect { sorted('created_at') }.to raise_error(ArgumentError, /created_at/)
    end
  end

  describe UserGroup do
    it_behaves_like 'a sortable user group', :user_group
  end

  describe Hmis::UserGroup do
    it_behaves_like 'a sortable user group', :hmis_user_group
  end
end
