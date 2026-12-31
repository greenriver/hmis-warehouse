###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserGroup, type: :model do
  let!(:user_group) { create :user_group }
  let!(:user_one) { create :user }
  let!(:user_two) { create :user }
  let!(:user_three) { create :user }

  describe 'A Group' do
    it 'provides methods to manage membership' do
      # starts empty
      expect(user_group.users.length).to be 0

      # can add a single user
      user_group.add(user_one)
      expect(user_group.users.reload.length).to be 1

      # can add an array of users
      user_group.add([user_two, user_three])
      expect(user_group.users.reload.length).to be 3

      # gracefully skips adding any existing users
      user_group.add([user_two, user_three])
      expect(user_group.users.reload.length).to be 3

      # can remove a single user
      user_group.remove(user_three)
      expect(user_group.users.reload.length).to be 2

      # can remove multiple users
      expect do
        user_group.remove([user_one, user_two])
      end.to change(user_group.user_group_members.only_deleted, :count).by(2)
      expect(user_group.users.reload.length).to be 0

      # gracefully handles removing non-existant users
      user_group.remove([user_one, user_two])
      expect(user_group.users.reload.length).to be 0

      # can re-add previously removed users
      expect do
        user_group.add([user_one, user_two])
      end.to change(user_group.user_group_members, :count).by(2).
        and change(user_group.user_group_members.with_deleted, :count).by(0) # restores deleted records

      expect(user_group.users.reload.length).to be 2
    end
  end

  describe 'membership history' do
    around(:example) { |ex| PaperTrailHelper.with_paper_trail { ex.run } }

    let(:editor) { create :user }

    def member_versions
      PaperTrail::Version.where(item_type: 'UserGroupMember', item_id: user_group.user_group_members.with_deleted.where(user_id: user_one.id).select(:id)).order(:id)
    end

    it 'records a version, attributed to the editor, when a removed member is added back' do
      PaperTrail.request(whodunnit: editor.id.to_s) do
        user_group.add(user_one)
        user_group.remove(user_one)
        user_group.add(user_one)
      end

      expect(member_versions.map(&:event)).to eq(['create', 'destroy', 'update'])
      expect(member_versions.last.whodunnit).to eq(editor.id.to_s)
      expect(member_versions.last.changeset['deleted_at'].last).to be_nil
    end

    it 'moves updated_at forward when a removed member is added back' do
      user_group.add(user_one)
      user_group.remove(user_one)
      member = user_group.user_group_members.with_deleted.find_by!(user_id: user_one.id)
      member.update_columns(updated_at: 2.days.ago)

      user_group.add(user_one)

      expect(member.reload.updated_at).to be_within(1.minute).of(Time.current)
    end

    it 'keeps one live row and writes no version when the user already has a live row beside a deleted one' do
      user_group.add(user_one)
      user_group.remove(user_one)
      user_group.user_group_members.create!(user_id: user_one.id)

      expect { user_group.add(user_one) }.not_to change(PaperTrail::Version, :count)

      expect(user_group.user_group_members.where(user_id: user_one.id).count).to eq(1)
    end

    it 'removes every live row for the user' do
      2.times { user_group.user_group_members.create!(user_id: user_one.id) }

      user_group.remove(user_one)

      expect(user_group.user_group_members.where(user_id: user_one.id)).to be_empty
      expect(member_versions.map(&:event)).to eq(['create', 'create', 'destroy', 'destroy'])
    end
  end
end
