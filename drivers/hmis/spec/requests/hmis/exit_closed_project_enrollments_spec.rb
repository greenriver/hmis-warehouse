###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe 'ExitClosedProjectEnrollments mutation', type: :request do
  include_context 'hmis base setup'

  let(:end_date) { Date.current - 1.month }
  let!(:e1) { create :hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, user: u1, entry_date: end_date - 3.months }
  let!(:e2) { create :hmis_hud_enrollment, data_source: ds1, project: p1, user: u1, entry_date: end_date + 1.day }
  let(:required_permissions) { [*HmisPermissionSets::ENROLLMENT_VISIBILITY, :can_edit_enrollments, :can_edit_project_details] }

  let(:mutation) do
    <<~GRAPHQL
      mutation ExitClosedProjectEnrollments($projectId: ID!) {
        exitClosedProjectEnrollments(projectId: $projectId) {
          project {
            id
          }
          exitedHouseholdCount
          exitedEnrollmentCount
          skippedHouseholds {
            householdId
            shortHouseholdId
            enrollmentId
            reason
          }
          errors {
            type
            fullMessage
          }
        }
      }
    GRAPHQL
  end

  before(:each) do
    p1.update!(operating_end_date: end_date)
    hmis_login(user)
  end

  def perform_mutation(project_id: p1.id)
    post_graphql({ project_id: project_id }) { mutation }
  end

  context 'when the user can exit closed project enrollments' do
    let!(:access_control) { create_access_control(hmis_user, p1, with_permission: required_permissions) }

    it 'exits exitable households and reports skipped ones' do
      response, result = perform_mutation
      expect(response.status).to eq(200), result.inspect
      payload = result.dig('data', 'exitClosedProjectEnrollments')

      expect(payload['errors']).to be_empty
      expect(payload['project']['id']).to eq(p1.id.to_s)
      expect(payload['exitedHouseholdCount']).to eq(1)
      expect(payload['exitedEnrollmentCount']).to eq(1)
      expect(payload['skippedHouseholds']).to contain_exactly(
        {
          'householdId' => e2.household_id,
          'shortHouseholdId' => Hmis::Hud::Household.short_id(e2.household_id),
          'enrollmentId' => nil,
          'reason' => Hmis::ClosedProjectEnrollmentsExiter::SKIP_REASONS[:entry_after_end_date],
        },
      )

      expect(e1.reload.exit.exit_date).to eq(end_date)
      expect(e2.reload.exit).to be_nil
    end

    it 'reports an enrollment with no HouseholdID by enrollment id' do
      e2.update_column(:HouseholdID, nil)

      response, result = perform_mutation
      expect(response.status).to eq(200), result.inspect
      payload = result.dig('data', 'exitClosedProjectEnrollments')

      expect(payload['skippedHouseholds']).to contain_exactly(
        {
          'householdId' => nil,
          'shortHouseholdId' => nil,
          'enrollmentId' => e2.id.to_s,
          'reason' => Hmis::ClosedProjectEnrollmentsExiter::SKIP_REASONS[:missing_household_id],
        },
      )
      expect(e2.reload.exit).to be_nil
    end

    it 'exposes canExitClosedProjectEnrollments on the project' do
      response, result = post_graphql({ id: p1.id }) do
        <<~GRAPHQL
          query GetProject($id: ID!) {
            project(id: $id) {
              access {
                canExitClosedProjectEnrollments
              }
            }
          }
        GRAPHQL
      end
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'project', 'access', 'canExitClosedProjectEnrollments')).to eq(true)
    end

    it 'returns an error and exits nothing when the project is not closed' do
      p1.update!(operating_end_date: Date.current + 1.day)

      response, result = nil
      expect { response, result = perform_mutation }.not_to change(Hmis::Hud::Exit, :count)
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'exitClosedProjectEnrollments', 'errors', 0, 'fullMessage')).to eq('Project must have an operating end date on or before today')
    end

    it 'returns an error and exits nothing when a run is already in progress for the project' do
      allow(GrdaWarehouseBase).to receive(:with_advisory_lock).and_return(false)

      response, result = nil
      expect { response, result = perform_mutation }.not_to change(Hmis::Hud::Exit, :count)
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'exitClosedProjectEnrollments', 'errors', 0, 'fullMessage')).to eq('Enrollments in this project are already being exited')
    end
  end

  context 'when the user lacks can_edit_project_details' do
    let!(:access_control) { create_access_control(hmis_user, p1, with_permission: required_permissions - [:can_edit_project_details]) }

    it 'is denied' do
      expect_access_denied perform_mutation
      expect(e1.reload.exit).to be_nil
    end
  end

  context 'when the user lacks can_edit_enrollments' do
    let!(:access_control) { create_access_control(hmis_user, p1, with_permission: required_permissions - [:can_edit_enrollments]) }

    it 'is denied' do
      expect_access_denied perform_mutation
      expect(e1.reload.exit).to be_nil
    end
  end

  context 'when the user has permissions at a different project' do
    let!(:p2) { create :hmis_hud_project, data_source: ds1, organization: o1, user: u1 }
    let!(:access_control) { create_access_control(hmis_user, p2, with_permission: required_permissions) }

    it 'is denied' do
      expect_access_denied perform_mutation
      expect(e1.reload.exit).to be_nil
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
