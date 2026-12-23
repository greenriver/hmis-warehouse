###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'roo'

RSpec.describe GrdaWarehouse::DocumentExports::HmisAccessControlsAuditExport, type: :model do
  around { |example| PaperTrailHelper.with_paper_trail { example.run } }

  let(:user) { create(:acl_user) }
  let(:role) { create(:hmis_role, name: 'Data Entry') }
  let(:access_group) { create(:hmis_access_group, name: 'All Projects') }

  def sheet_rows(group_name)
    user_group = create(:hmis_user_group, name: group_name)
    create(:hmis_access_control, role: role, access_group: access_group, user_group: user_group)

    export = described_class.new(user_id: user.id)
    export.perform

    Tempfile.create(['audit', '.xlsx']) do |file|
      file.binmode
      file.write(export.file_data)
      file.flush
      Roo::Excelx.new(file.path).sheet(0).to_a
    end
  end

  def column(rows, header)
    rows.drop(1).map { |row| row[rows.first.index(header)] }
  end

  it 'keeps a user group name containing a line break intact in its cell' do
    rows = sheet_rows("Night\nShelter")

    expect(rows.first).to include('Date Changed', 'Entity Name', 'Event')
    expect(column(rows, 'Entity Name').join("\n")).to include("Night\nShelter")
  end

  it 'writes one header row followed by the history rows' do
    rows = sheet_rows('Night Shelter')

    expect(rows.count { |row| row.first == 'Date Changed' }).to eq(1)
    expect(column(rows, 'Entity Name').join("\n")).to include('Night Shelter')
  end

  describe 'a description update containing a line break' do
    let!(:first_group) { create(:hmis_access_group, name: 'First Collection') }
    let!(:second_group) { create(:hmis_access_group, name: 'Second Collection', description: 'Old text') }

    before do
      create(:hmis_access_control, role: role, access_group: first_group, user_group: create(:hmis_user_group, name: 'First Group'))
      create(:hmis_access_control, role: role, access_group: second_group, user_group: create(:hmis_user_group, name: 'Second Group'))
    end

    def export_rows
      export = described_class.new(user_id: user.id)
      export.perform

      Tempfile.create(['audit', '.xlsx']) do |file|
        file.binmode
        file.write(export.file_data)
        file.flush
        Roo::Excelx.new(file.path).sheet(0).to_a
      end
    end

    def changes_for(rows, entity_name)
      rows.drop(1).select { |row| row[rows.first.index('Entity Name')] == entity_name }.
        map { |row| row[rows.first.index('Changes')] }.join("\n")
    end

    {
      'a Windows line break' => "Line one\r\nLine two",
      'a lone carriage return' => "Line one\rLine two",
    }.each do |label, text|
      it "builds the workbook and keeps the text in one cell for #{label}" do
        second_group.update!(description: text)

        rows = export_rows

        expect(rows.count { |row| row.first == 'Date Changed' }).to eq(1)
        changes = changes_for(rows, 'Data Entry x Second Collection x Second Group')
        expect(changes).to match(/Old text.*Line one\s+Line two/m)
      end
    end
  end
end
