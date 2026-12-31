###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccessControlUpload, type: :model do
  let!(:access_control_upload) { create :access_control_upload }

  let!(:ds1) { create :source_data_source, id: 1 }
  let!(:o1) { create :hud_organization, data_source_id: ds1.id }
  let!(:p1) { create :hud_project, data_source_id: ds1.id, OrganizationID: o1.OrganizationID }
  let!(:p_coc1) { create :hud_project_coc, data_source_id: ds1.id, ProjectID: p1.ProjectID, CoCCode: 'XX-500' }
  let!(:p_group) { create :project_group, name: 'Additional XX-500 Projects' }

  before(:all) do
    GrdaWarehouse::Utility.clear!
  end
  describe 'importing' do
    it 'has attachment' do
      expect(access_control_upload.file).to be_present
    end
    it 'processes upload' do
      access_control_upload.pre_process!
      aggregate_failures do
        expect(access_control_upload.datasets.count).to eq(6)
        expect(access_control_upload.users.count).to eq(1)
        expect(access_control_upload.roles.count).to eq(2)
        expect(access_control_upload.collections.count).to eq(3)
        expect(access_control_upload.access_controls.count).to eq(3)
        # No cohorts, so we have some errors to check for
        expect(access_control_upload.collections.detect { |c| c['name'] == 'Care Coordination Cohorts' }['cohorts'].select { |c| c['found'] == false }.count).to eq(2)
      end
    end
    it 'imports data' do
      GrdaWarehouse::WarehouseReports::ReportDefinition.maintain_report_definitions
      access_control_upload.pre_process!
      aggregate_failures do
        expect do
          access_control_upload.import!
        end.to change(User, :count).by(1)
        # These all get imported in the expect block
        expect(Role.pluck(:name)).to include('Care Coordinators', 'Report Runners')
        expect(AccessControl.not_system.count).to eq(3)
        expect(Collection.not_system.count).to eq(3)
        # Since we didn't make the cohorts, confirm, the cohort collection is empty
        expect(Collection.find_by_name('Care Coordination Cohorts').cohorts.count).to eq(0)
        expect(Collection.find_by_name('XX-500 Projects').coc_codes.pluck(:coc_code)).to eq(['XX-500'])
        expect(Collection.find_by_name('XX-500 Projects').project_access_groups.count).to eq(1)
        expect(Collection.find_by_name('Approved Reports').reports.count).to eq(2)
      end
    end
    # import! runs in a Delayed::Job, so nothing sets whodunnit for it the way
    # ApplicationController does for a request
    it 'attributes the versions it writes to the uploading user' do
      GrdaWarehouse::WarehouseReports::ReportDefinition.maintain_report_definitions
      access_control_upload.pre_process!
      # Only inspect versions this import wrote, rather than relying on PaperTrail
      # being disabled for everything that ran before it
      max_version_id = GrPaperTrail::Version.maximum(:id) || 0
      PaperTrailHelper.with_paper_trail do
        # nothing outside the request cycle sets these
        PaperTrail.request(whodunnit: nil, controller_info: {}) do
          access_control_upload.import!
        end
      end

      versioned_types = [
        Role.sti_name,
        UserGroup.sti_name,
        UserGroupMember.sti_name,
        AccessControl.sti_name,
        Collection.sti_name,
        Agency.sti_name,
        User.sti_name,
      ]
      versions = GrPaperTrail::Version.
        where(id: (max_version_id + 1)..).
        where(item_type: versioned_types, event: 'create')
      aggregate_failures do
        expect(versions.count).to be > 0
        expect(versions.map(&:item_type).uniq).to contain_exactly(*versioned_types)
        expect(versions.pluck(:whodunnit).uniq).to eq([access_control_upload.user_id.to_s])
        expect(versions.pluck(:user_id).uniq).to eq([access_control_upload.user_id])
      end
    end

    describe 'an existing group named in the workbook' do
      let(:workbook_group) { access_control_upload.user_groups.values.first }
      let(:group) { create(:user_group, name: workbook_group[:name]) }
      let(:extra_member) { create(:user) }

      before do
        GrdaWarehouse::WarehouseReports::ReportDefinition.maintain_report_definitions
        access_control_upload.pre_process!
        group.add(extra_member)
      end

      it 'soft-deletes and versions the membership of a user the workbook leaves out' do
        membership = group.user_group_members.find_by!(user_id: extra_member.id)

        PaperTrailHelper.with_paper_trail { access_control_upload.import! }

        expect(group.reload.users.pluck(:email)).to match_array(workbook_group[:users].uniq)
        expect(UserGroupMember.with_deleted.find_by(id: membership.id)&.deleted_at).to be_present
        destroyed = GrPaperTrail::Version.where(item_type: UserGroupMember.sti_name, item_id: membership.id, event: 'destroy')
        expect(destroyed.pluck(:whodunnit)).to eq([access_control_upload.user_id.to_s])
      end

      it 'clears cached permissions after the import is committed' do
        connection = ApplicationRecord.connection
        transactions_at_clear = []
        allow(User).to receive(:clear_cached_permissions).and_wrap_original do |clear|
          transactions_at_clear << connection.open_transactions
          clear.call
        end
        transactions_before_import = connection.open_transactions

        access_control_upload.import!

        expect(transactions_at_clear.last).to eq(transactions_before_import)
      end
    end
  end
end
