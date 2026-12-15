###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../requests/hmis/login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe Hmis::User, type: :model do
  include_context 'hmis base setup'

  let(:hmis_user) { create(:hmis_user) }

  describe '#full_name' do
    it 'joins first and last name' do
      user = build(:hmis_user, first_name: 'Jane', last_name: 'Doe')
      expect(user.full_name).to eq('Jane Doe')
    end

    it 'returns nil when both names are blank' do
      user = build(:hmis_user, first_name: '', last_name: '')
      expect(user.full_name).to be_nil
    end
  end

  describe '#update_unique_session_id!' do
    it 'writes to hmis_unique_session_id' do
      hmis_user.update_unique_session_id!('hmis-session-abc')
      hmis_user.reload

      expect(hmis_user.hmis_unique_session_id).to eq('hmis-session-abc')
    end

    it 'leaves the warehouse unique_session_id column untouched' do
      # alias_attribute aliases unique_session_id -> hmis_unique_session_id on the model,
      # so we query the raw column directly to verify isolation.
      uid = hmis_user.id.to_i
      raw_before = ApplicationRecord.connection.select_value(
        ApplicationRecord.sanitize_sql_array(['SELECT unique_session_id FROM users WHERE id = ?', uid]),
      )

      hmis_user.update_unique_session_id!('hmis-session-abc')

      raw_after = ApplicationRecord.connection.select_value(
        ApplicationRecord.sanitize_sql_array(['SELECT unique_session_id FROM users WHERE id = ?', uid]),
      )

      expect(raw_after).to eq(raw_before)
    end

    it 'raises NotPersistedError when called on an unsaved record', :devise_only do
      new_user = build(:hmis_user)
      expect { new_user.update_unique_session_id!('x') }.to raise_error(Devise::Models::Compatibility::NotPersistedError)
    end
  end

  describe '#rotate_unique_session_id!', :devise_only do
    def stored_tokens
      User.where(id: hmis_user.id).pick(:unique_session_id, :hmis_unique_session_id)
    end

    before { User.where(id: hmis_user.id).update_all(unique_session_id: 'warehouse-current', hmis_unique_session_id: 'hmis-current') }

    it 'replaces the HMIS token and leaves the warehouse token alone when given the current HMIS token' do
      hmis_user.rotate_unique_session_id!(from: 'hmis-current')

      warehouse_token, hmis_token = stored_tokens
      aggregate_failures do
        expect(warehouse_token).to eq('warehouse-current')
        expect(hmis_token).not_to be_in([nil, 'hmis-current'])
      end
    end

    it 'leaves both tokens alone when given a token a newer sign-in replaced' do
      hmis_user.rotate_unique_session_id!(from: 'hmis-displaced')

      expect(stored_tokens).to eq(['warehouse-current', 'hmis-current'])
    end
  end

  describe '.with_hmis_access_in_data_source' do
    let!(:ds2) { create(:hmis_data_source) }

    let!(:this_ds_user) { create(:hmis_user, data_source: ds1) }
    let!(:other_ds_user) { create(:hmis_user, data_source: ds2) }
    let!(:warehouse_only_user) { create(:user, first_name: 'Warehouse Only') }

    before do
      create_access_control(this_ds_user, ds1)
      create_access_control(other_ds_user, ds2)
    end

    it 'includes only users with HMIS access in the requested data source' do
      users = Hmis::User.with_hmis_access_in_data_source(ds1.id)

      expect(users).to include(this_ds_user)
      expect(users).not_to include(other_ds_user)
      expect(users).not_to include(warehouse_only_user)
    end
  end

  describe 'permission methods' do
    let!(:user_with_role) { create(:hmis_user, data_source: ds1) }
    let!(:user_without_role) { create(:hmis_user, data_source: ds1) }

    before do
      create_access_control(user_with_role, ds1, with_permission: :can_view_project)
    end

    it 'returns true for a permission granted via a role' do
      expect(user_with_role.can_view_project?).to be true
    end

    it 'returns falsey when the user has no roles granting the permission' do
      expect(user_without_role.can_view_project?).to be_falsey
    end

    it 'supports multi-permission check with mode: :all' do
      expect(user_with_role.permissions?(:can_view_project, :can_edit_enrollments, mode: :all)).to be false
      expect(user_with_role.permissions?(:can_view_project, mode: :all)).to be true
    end
  end

  describe 'CVE-2026-32700 - confirmation token/unconfirmed_email sync', :devise_only do
    it 'prevents desync when a concurrent request modifies unconfirmed_email mid-flight' do
      attacker_email = 'attacker@example.com'
      victim_email   = 'victim@example.com'

      user = create(:hmis_user)
      # HMIS skips confirmation routes, so stub the notification to avoid routing errors
      allow(user).to receive(:send_devise_notification)

      # First email change — clears dirty tracking; in-memory clean value is now attacker_email
      user.update!(email: attacker_email)

      # Simulate a concurrent request stomping unconfirmed_email in the DB
      # while the attacker's AR instance is still in memory
      Hmis::User.where(id: user.id).update_all(
        unconfirmed_email: victim_email,
        confirmation_token: 'injected_token',
      )

      # Second update with the same email — without the patch, AR considers
      # unconfirmed_email unchanged (still attacker_email in memory) and
      # omits it from the UPDATE, leaving victim_email in the DB
      user.update!(email: attacker_email)

      user.reload
      expect(user.unconfirmed_email).to eq(attacker_email)
      expect(user.confirmation_token).not_to eq('injected_token')
    end
  end
  # The batch counterpart to can_access_hmis_data_source?, used by the User Directory
  # report to avoid a query per user per data source. It delegates the per-data-source
  # lookup to .with_hmis_access_in_data_source (covered above), so these examples pin
  # what the batch method itself adds: the shape of the hash, the multi-data-source
  # keying, and agreement with the per-user checker.
  describe '.accessible_hmis_data_source_ids_by_user_id' do
    let!(:ds2) { create(:hmis_data_source) }
    let!(:ds1_user) { create(:hmis_user, data_source: ds1) }
    let!(:no_access_user) { create(:hmis_user, data_source: ds1) }

    it 'returns an empty hash when nobody has HMIS access' do
      expect(described_class.accessible_hmis_data_source_ids_by_user_id).to eq({})
    end

    it 'maps a user id to the data sources they can reach, omitting users with none' do
      create_access_control(ds1_user, ds1)

      expect(described_class.accessible_hmis_data_source_ids_by_user_id).to eq(ds1_user.id => [ds1.id])
    end

    it 'lists every data source a user can reach' do
      create_access_control(ds1_user, ds1)
      create_access_control(ds1_user, ds2)

      result = described_class.accessible_hmis_data_source_ids_by_user_id
      expect(result.keys).to contain_exactly(ds1_user.id)
      expect(result[ds1_user.id]).to contain_exactly(ds1.id, ds2.id)
    end

    it 'keys each user separately' do
      create_access_control(ds1_user, ds1)
      create_access_control(no_access_user, ds2)

      expect(described_class.accessible_hmis_data_source_ids_by_user_id).
        to eq(ds1_user.id => [ds1.id], no_access_user.id => [ds2.id])
    end

    it 'omits the system user' do
      # Inherited from with_hmis_access_in_data_source, but the directory report relies on
      # it: the system user would otherwise be listed as an HMIS user.
      create_access_control(User.system_user.related_hmis_user(ds1), ds1)
      create_access_control(ds1_user, ds1)

      expect(described_class.accessible_hmis_data_source_ids_by_user_id.keys).
        not_to include(User.system_user.id)
    end

    it 'agrees with the per-user checker, for access granted below the data source' do
      # Access via a project rather than the whole data source, so this also covers the
      # entity-walking the report depends on.
      create_access_control(ds1_user, p1)
      result = described_class.accessible_hmis_data_source_ids_by_user_id

      aggregate_failures do
        expect(result.fetch(ds1_user.id, []).include?(ds1.id)).
          to eq(ds1_user.can_access_hmis_data_source?(ds1.id))
        expect(result.fetch(no_access_user.id, []).include?(ds1.id)).
          to eq(no_access_user.can_access_hmis_data_source?(ds1.id))
      end
    end
  end

  describe '#can_administer_hmis_in_data_source?' do
    let(:other_ds) { create(:hmis_data_source) }
    let(:user) { create(:hmis_user) }

    it 'is true through an access control that grants the permission on an entity in the data source' do
      create_access_control(user, ds1, with_permission: [:can_administer_hmis])
      expect(user.can_administer_hmis_in_data_source?(ds1)).to eq(true)
    end

    it 'is false when the permission is granted only in another HMIS data source' do
      create_access_control(user, other_ds, with_permission: [:can_administer_hmis])
      create_access_control(user, ds1, without_permission: [:can_administer_hmis])
      expect(user.can_administer_hmis?).to eq(true)
      expect(user.can_administer_hmis_in_data_source?(ds1)).to eq(false)
    end

    it 'is false when the user has every other permission in the data source' do
      create_access_control(user, ds1, without_permission: [:can_administer_hmis])
      expect(user.can_administer_hmis_in_data_source?(ds1)).to eq(false)
    end
  end

  describe '#hmis_access_error_for' do
    let(:user) { create(:hmis_user) }

    it 'is nil for any user while the HMIS is live' do
      expect(user.hmis_access_error_for(ds1)).to be_nil
    end

    context 'before the go-live time' do
      before { ds1.update!(hmis_go_live_at: 1.day.from_now) }

      it 'returns no_hmis_access for a user who cannot administer HMIS, even with HMIS access in the data source' do
        create_access_control(user, ds1, without_permission: [:can_administer_hmis])
        expect(user.hmis_access_error_for(ds1)).to eq(:no_hmis_access)
      end

      it 'is nil for a user who can administer HMIS in that data source' do
        create_access_control(user, ds1, with_permission: [:can_administer_hmis])
        expect(user.hmis_access_error_for(ds1)).to be_nil
      end
    end
  end
end
