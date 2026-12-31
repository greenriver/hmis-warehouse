###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class UserGroupMember < ApplicationRecord
  acts_as_paranoid
  has_paper_trail

  belongs_to :user_group, inverse_of: :user_group_members
  belongs_to :user, inverse_of: :user_group_members

  def self.describe_changes(version, changes, _excluded_fields = [])
    return ["Added user \"#{restored_member_name(version)}\" back to group"] if membership_restored?(version, changes)

    # Get the user name from the version's item
    user_name = if version.item
      version.item.user&.name || "User ID #{version.item.user_id}"
    else
      # The destroyed row is gone, so derive the user from the (already parsed) changeset, falling back
      # to the raw object_changes YAML.
      # PaperTrail.serializer.load reads config.active_record.yaml_column_permitted_classes
      # (config/application.rb) — no need to duplicate that list here.
      object_changes = changes.presence || begin
        if version.object_changes.is_a?(String)
          PaperTrail.serializer.load(version.object_changes)
        else
          version.object_changes
        end
      end
      user_id = object_changes&.dig('user_id', 1) || object_changes&.dig('user_id', 0)

      if user_id
        # Try to find the user by ID (including deleted users)
        user = User.with_deleted.find_by(id: user_id)
        user&.name || "User ID #{user_id}"
      else
        'Unknown User'
      end
    end

    case version.event
    when 'create'
      ["Added user \"#{user_name}\" to group"]
    when 'update'
      changes.map do |field, values|
        from, to = values
        "Changed #{field.humanize.titleize}: from #{render_changed_value(field, from)} to #{render_changed_value(field, to)}"
      end
    when 'destroy'
      ["Removed user \"#{user_name}\" from group"]
    else
      ['Modified user group membership']
    end
  end

  def self.membership_restored?(version, changes)
    version.event == 'update' && changes.is_a?(Hash) && changes.key?('deleted_at') && changes['deleted_at'].last.nil?
  end

  # version.item leaves out deleted rows, and the row may have been removed again since
  def self.restored_member_name(version)
    user_id = with_deleted.find_by(id: version.item_id)&.user_id
    User.with_deleted.find_by(id: user_id)&.name || (user_id ? "User ID #{user_id}" : 'Unknown User')
  end

  def self.render_changed_value(_field, value)
    return 'nil' if value.nil?

    return value.to_s
  end

  def entity_name
    "#{user_group&.name || 'Unknown Group'}: #{user&.name || 'Unknown User'}"
  end
end
