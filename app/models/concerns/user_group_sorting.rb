###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module UserGroupSorting
  extend ActiveSupport::Concern

  SORT_OPTIONS = {
    'name' => 'Name',
    'recently_added' => 'Recently Added',
    'recently_changed' => 'Recently Changed',
  }.freeze
  DEFAULT_SORT = 'name'

  included do
    include ArelHelper
  end

  module ClassMethods
    def sort_by_option(option)
      by_name = [arel_table[:name].asc, arel_table[:id].asc]

      case option
      when 'name'
        order(*by_name)
      when 'recently_added'
        order(arel_table[:created_at].desc, *by_name)
      when 'recently_changed'
        order(last_changed_at.desc, *by_name)
      else
        raise ArgumentError, "unknown sort option: #{option.inspect}"
      end
    end

    # Adding or removing a user writes only to the member table and leaves the group's updated_at alone.
    # GREATEST ignores NULL, so a group that never had members falls back to its own timestamp.
    private def last_changed_at
      members = reflect_on_association(:user_group_members).klass.with_deleted
      member_table = members.arel_table
      latest_member_change = members.
        where(member_table[:user_group_id].eq(arel_table[:id])).
        select(member_table[:updated_at].maximum)

      greatest(arel_table[:updated_at], Arel::Nodes::Grouping.new(latest_member_change.arel.ast))
    end
  end
end
