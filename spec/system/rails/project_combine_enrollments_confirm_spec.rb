###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'Project edit combine enrollments confirm', type: :rails_system do
  include_context 'RailsSystemHelper'

  let(:label) { 'Combine contiguous enrollments during import?' }
  let(:on_text) { 'The next import will merge contiguous enrollments for this project and remove the merged-away enrollments and their records. Continue?' }
  let(:off_text) { 'The next import will stop merging enrollments for this project. Enrollments already merged stay merged until an import covers their dates. Continue?' }
  let!(:user) { create(:acl_user) }
  let!(:data_source) { create(:source_data_source) }
  let!(:organization) { create(:hud_organization, data_source: data_source) }
  let!(:project) do
    create(
      :hud_project,
      data_source_id: data_source.id,
      OrganizationID: organization.OrganizationID,
      combine_enrollments: starting_flag,
    )
  end
  let(:starting_flag) { false }

  before do
    Collection.maintain_system_groups
    role = create(:role, can_view_projects: true, can_edit_projects: true, can_edit_data_sources: true, can_manage_config: true)
    collection = create(:collection)
    collection.set_viewables({ projects: [project.id], data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in_user(user)
    visit edit_project_path(project)
  end

  context 'when the flag starts off' do
    it 'asks before turning it on, and leaves it off when declined', js: true do
      check label, allow_label_click: true

      message = dismiss_confirm { click_button 'Save' }

      expect(message).to eq(on_text)
      expect(project.reload.combine_enrollments).to eq(false)
    end

    it 'saves when Save is clicked again after declining', js: true do
      check label, allow_label_click: true
      dismiss_confirm { click_button 'Save' }

      accept_confirm { click_button 'Save' }

      expect(page).to have_current_path(project_path(project), ignore_query: true)
      expect(project.reload.combine_enrollments).to eq(true)
    end

    it 'turns it on when the confirm is accepted', js: true do
      check label, allow_label_click: true

      message = accept_confirm { click_button 'Save' }

      expect(message).to eq(on_text)
      expect(page).to have_current_path(project_path(project), ignore_query: true)
      expect(project.reload.combine_enrollments).to eq(true)
    end

    it 'saves without asking when the checkbox was not changed', js: true do
      expect do
        dismiss_confirm { click_button 'Save' }
      end.to raise_error(Capybara::ModalNotFound)

      expect(project.reload.combine_enrollments).to eq(false)
    end
  end

  context 'when the flag starts on' do
    let(:starting_flag) { true }

    it 'asks before turning it off, and leaves it on when declined', js: true do
      uncheck label, allow_label_click: true

      message = dismiss_confirm { click_button 'Save' }

      expect(message).to eq(off_text)
      expect(project.reload.combine_enrollments).to eq(true)
    end

    it 'turns it off when the confirm is accepted', js: true do
      uncheck label, allow_label_click: true

      message = accept_confirm { click_button 'Save' }

      expect(message).to eq(off_text)
      expect(page).to have_current_path(project_path(project), ignore_query: true)
      expect(project.reload.combine_enrollments).to eq(false)
    end
  end
end
