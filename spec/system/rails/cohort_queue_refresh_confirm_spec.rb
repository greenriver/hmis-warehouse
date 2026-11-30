###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'Cohort edit Queue Refresh Now', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:user) { create(:acl_user) }
  let!(:cohort) { create(:cohort, name: 'Saved name', project_group: create(:project_group)) }
  let(:maintenance_jobs) { Delayed::Job.jobs_for_class('method_name: :maintain') }
  let(:confirm_text) { 'Refresh uses the saved settings. Unsaved changes on this page will be lost.' }

  before do
    Collection.maintain_system_groups
    setup_access_control(user, create(:role, can_configure_cohorts: true), Collection.system_collection(:cohorts))
    Delayed::Job.delete_all
    sign_in_user(user)
    visit edit_cohort_path(cohort)
  end

  after { Delayed::Job.delete_all }

  it 'queues the refresh without asking when the form is unchanged', js: true do
    expect do
      dismiss_confirm { click_link 'Queue Refresh Now' }
    end.to raise_error(Capybara::ModalNotFound)

    expect(page).to have_content('Cohort maintenance queued.')
    expect(maintenance_jobs.count).to eq(1)
  end

  it 'asks before discarding unsaved edits, and keeps them when dismissed', js: true do
    fill_in 'Name', with: 'Unsaved name'

    message = dismiss_confirm { click_link 'Queue Refresh Now' }

    expect(message).to eq(confirm_text)
    expect(page).to have_field('Name', with: 'Unsaved name')
    expect(maintenance_jobs.count).to eq(0)
  end
end
