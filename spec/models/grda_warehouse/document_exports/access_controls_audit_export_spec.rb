###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'roo'

RSpec.describe GrdaWarehouse::DocumentExports::AccessControlsAuditExport, type: :model do
  around { |example| PaperTrailHelper.with_paper_trail { example.run } }

  let(:user) { create(:acl_user) }
  let(:role) { create(:role, name: 'Report Viewer') }
  let(:collection) { create(:collection, name: 'All Projects') }

  def sheet_rows(group_name)
    user_group = create(:user_group, name: group_name)
    create(:access_control, role: role, collection: collection, user_group: user_group)

    export = described_class.new(user_id: user.id)
    export.perform

    Tempfile.create(['audit', '.xlsx']) do |file|
      file.binmode
      file.write(export.file_data)
      file.flush
      Roo::Excelx.new(file.path).sheet(0).to_a
    end
  end

  it 'keeps a user group name containing a line break intact in its cell' do
    rows = sheet_rows("Night\nShelter")

    expect(rows.first).to include('Date Changed', 'Entity Name', 'Event')
    entity_names = rows.drop(1).map { |row| row[rows.first.index('Entity Name')] }
    expect(entity_names).to include("Report Viewer x All Projects x Night\nShelter")
  end

  it 'writes one header row followed by the history rows' do
    rows = sheet_rows('Night Shelter')

    expect(rows.count { |row| row.first == 'Date Changed' }).to eq(1)
    expect(rows.drop(1).map { |row| row[rows.first.index('Entity Name')] }.uniq).to eq(['Report Viewer x All Projects x Night Shelter'])
  end
end
