###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/hud_enrollment_builders'

RSpec.describe ProjectPassFail::ProjectPassFail, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:project) { create_project(project_type: 0) }
  let(:collection) { create(:collection) }
  let(:user) do
    create(:acl_user).tap do |u|
      setup_access_control(u, create(:role, can_view_assigned_reports: true, can_view_projects: true), collection)
    end
  end

  before do
    collection.set_viewables({ projects: [project.id] })
    create_enrollment(client: create_client_with_warehouse_link, project: project, entry_date: Date.new(2026, 2, 1))
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  it 'records the report as the parent of each project APR it runs' do
    report = described_class.create!(
      user_id: user.id,
      options: { 'filters' => { 'start' => '2026-01-01', 'end' => '2026-12-31', 'project_ids' => [project.id] } },
    )

    report.run_and_save!

    expect(report.projects.map { |pf_project| pf_project.apr.parent_report }).to eq([report])
  end
end
