###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Hmis::UserGroup < ApplicationRecord
  acts_as_paranoid
  has_paper_trail
  include UserPermissionCache
  include HistoryDescriptions
  include UserGroupSorting

  has_many :access_controls, inverse_of: :user_group
  has_many :user_group_members, class_name: '::Hmis::UserGroupMember', inverse_of: :user_group
  has_many :users, through: :user_group_members

  after_save :invalidate_user_permission_cache

  scope :with_user_id, ->(user_id) do
    joins(:user_group_members).
      merge(Hmis::UserGroupMember.where(user_id: user_id))
  end

  def self.text_search(text)
    return none unless text.present?

    query = "%#{text}%"
    where(
      arel_table[:name].matches(query).
      or(arel_table[:description].matches(query)),
    )
  end

  def self.system_user_group
    group = find_by(name: 'System User Group', system: true)
    return group if group.present?

    group = create(name: 'System User Group', system: true)
    group.add(User.system_user)
    group
  end

  def add(users)
    # Force individual queries for paper_trail
    Array.wrap(users).uniq.each do |user|
      add_member(user)
    end
  end

  def remove(users)
    # Force individual queries for paper_trail
    Array.wrap(users).uniq.each do |user|
      user_group_members.where(user_id: user.id).to_a.each(&:destroy!)
    end
  end

  def self.options_for_select
    order(name: :asc).pluck(:name, :id)
  end

  # Restoring through paper_trail.update_columns records a version; Paranoia's restore does not
  private def add_member(user)
    return if user_group_members.exists?(user_id: user.id)

    removed = user_group_members.only_deleted.where(user_id: user.id).order(:id).last
    if removed
      removed.paper_trail.update_columns('deleted_at' => nil, 'updated_at' => Time.current)
    else
      user_group_members.create!(user_id: user.id)
    end
  end
end
