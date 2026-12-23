###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Exercises the shared Base behavior (CSV export + permissions note) through the Legacy subclass.
RSpec.describe Audit::CohortAccess::Base do
  around(:each) { |example| PaperTrailHelper.with_paper_trail { example.run } }

  let(:cohort) { create(:cohort) }
  let(:user) { create(:user) }
  let(:group) { create(:access_group) }

  subject(:audit) { Audit::CohortAccess::Legacy.new(cohort.reload) }

  before do
    travel_to(Time.zone.parse('2025-01-01 12:00:00')) do
      group.add_viewable(cohort)
      group.add(user)
    end
  end

  describe '#to_csv' do
    let(:csv) { audit.to_csv }

    it 'includes the permissions disclaimer note' do
      expect(csv).to include(Audit::CohortAccess::Base::PERMISSIONS_NOTE)
    end

    it 'includes a header row with the enriched columns' do
      expect(csv).to include('Affected User', 'Effect', 'Path')
    end

    it 'includes a row naming the affected user and a grant effect' do
      expect(csv).to include(user.name)
      expect(csv).to match(/Granted/)
    end
  end

  describe '#to_csv with a formula-like affected user name' do
    let(:user) { create(:user, first_name: '=SUM(A1)', last_name: 'Tester') }
    let(:rows) { CSV.parse(audit.to_csv) }

    it 'exports the name as text and leaves the note and header rows unchanged' do
      expect(rows.first).to eq(['# ' + Audit::CohortAccess::Base::PERMISSIONS_NOTE])
      expect(rows.second).to eq(['Changed At', 'Editor', 'Path', 'Affected User', 'Event', 'Effect', 'Changes'])
      expect(rows.drop(2).map { |row| row[3] }.uniq).to eq(["'=SUM(A1) Tester"])
    end
  end

  describe '#to_csv with a formula-like editor name' do
    let(:editor) { create(:user, first_name: '=SUM(A1)', last_name: 'Editor') }
    let(:editors) { CSV.parse(audit.to_csv).drop(2).map { |row| row[1] } }

    before do
      travel_to(Time.zone.parse('2025-01-01 13:00:00')) { group.add(editor) }
      travel_to(Time.zone.parse('2025-01-02 12:00:00')) do
        PaperTrail.request(whodunnit: editor.id.to_s) { group.add(create(:user)) }
      end
    end

    it 'exports the editor name as text' do
      expect(editors).to include("'=SUM(A1) Editor")
      expect(editors.grep(/\A=/)).to be_empty
    end
  end

  describe '#current_access' do
    it 'returns user_accesses with path labels for each active user' do
      ua = audit.current_access.user_accesses.find { |a| a.user.id == user.id }
      expect(ua).to be_present
      expect(ua.path_labels).to all(be_a(String))
    end

    it 'excludes soft-deleted users' do
      user.update_column(:deleted_at, Time.current)
      expect(audit.current_access.users.map(&:id)).not_to include(user.id)
    end

    it 'excludes the system user from current access' do
      system_user = User.system_user
      travel_to(Time.zone.parse('2025-01-01 12:00:00')) { group.add(system_user) }
      expect(audit.current_access.users.map(&:id)).not_to include(system_user.id)
    end

    it 'excludes and does not raise for a user id with no matching row (e.g. hard-deleted via retention purge)' do
      purged_user_id = user.id
      # Hard-delete via delete_all to bypass the model's dependent: :destroy callbacks, so the
      # AccessGroupMember row (and its active membership) survives, the way a retention purge that
      # only targets `users` would. (really_destroy! would cascade and remove the membership too.)
      User.where(id: purged_user_id).delete_all

      expect { audit.current_access }.not_to raise_error
      expect(audit.current_access.user_accesses.map(&:user)).to all(be_present)
      expect(audit.current_access.users.map(&:id)).not_to include(purged_user_id)
    end

    it 'excludes a deactivated user' do
      user.update_column(:active, false)
      expect(audit.current_access.users.map(&:id)).not_to include(user.id)
    end

    it 'excludes a user whose account has expired', :devise_only do
      user.update_column(:expired_at, 1.day.ago)
      expect(audit.current_access.users.map(&:id)).not_to include(user.id)
    end

    it 'excludes an unconfirmed user', :devise_only do
      user.update_column(:confirmed_at, nil)
      expect(audit.current_access.users.map(&:id)).not_to include(user.id)
    end
  end

  describe '#events' do
    it 'excludes events where the only affected user is the system user' do
      system_user = User.system_user
      travel_to(Time.zone.parse('2025-01-01 13:00:00')) { group.add(system_user) }
      system_events = audit.events.select { |e| e.affected_user&.id == system_user.id }
      expect(system_events).to be_empty
    end

    it 'still includes a deactivated user\'s historical grant event' do
      user.update_column(:active, false)
      grant_events = audit.events.select { |e| e.affected_user&.id == user.id && e.effect == :granted }
      expect(grant_events).not_to be_empty
    end
  end
end
