###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::UserGroup, type: :model do
  around(:example) { |ex| PaperTrailHelper.with_paper_trail { ex.run } }

  let!(:user_group) { create(:hmis_user_group) }
  let!(:user) { create(:hmis_user) }
  let(:editor) { create(:user) }

  def member_versions
    PaperTrail::Version.where(item_type: 'Hmis::UserGroupMember', item_id: user_group.user_group_members.with_deleted.where(user_id: user.id).select(:id)).order(:id)
  end

  it 'records a version, attributed to the editor, when a removed member is added back' do
    PaperTrail.request(whodunnit: editor.id.to_s) do
      user_group.add(user)
      user_group.remove(user)
      user_group.add(user)
    end

    expect(member_versions.map(&:event)).to eq(['create', 'destroy', 'update'])
    expect(member_versions.last.whodunnit).to eq(editor.id.to_s)
    expect(member_versions.last.changeset['deleted_at'].last).to be_nil
  end

  it 'moves updated_at forward when a removed member is added back' do
    user_group.add(user)
    user_group.remove(user)
    member = user_group.user_group_members.with_deleted.find_by!(user_id: user.id)
    member.update_columns(updated_at: 2.days.ago)

    user_group.add(user)

    expect(member.reload.updated_at).to be_within(1.minute).of(Time.current)
  end

  it 'keeps one live row and writes no version when the user already has a live row beside a deleted one' do
    user_group.add(user)
    user_group.remove(user)
    user_group.user_group_members.create!(user_id: user.id)

    expect { user_group.add(user) }.not_to change(PaperTrail::Version, :count)

    expect(user_group.user_group_members.where(user_id: user.id).count).to eq(1)
  end

  it 'removes every live row for the user' do
    2.times { user_group.user_group_members.create!(user_id: user.id) }

    user_group.remove(user)

    expect(user_group.user_group_members.where(user_id: user.id)).to be_empty
    expect(member_versions.map(&:event)).to eq(['create', 'create', 'destroy', 'destroy'])
  end
end
