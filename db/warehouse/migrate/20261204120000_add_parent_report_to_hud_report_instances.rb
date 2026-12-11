###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class AddParentReportToHudReportInstances < ActiveRecord::Migration[8.1]
  def change
    add_reference :hud_report_instances, :parent_report, polymorphic: true, index: false
  end
end
