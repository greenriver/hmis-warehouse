###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::ClientSplitHistory, type: :model do
  describe '.backfill_split_by_user_id!' do
    let(:split) { create(:grda_warehouse_client_split_history, split_from: 1, split_into: 1001) }

    def create_version(**attrs)
      defaults = {
        item_type: 'GrdaWarehouse::Hud::Client',
        item_id: split.split_into,
        event: 'create',
      }
      create(:grda_warehouse_version, **defaults.merge(attrs))
    end

    def backfilled_user_id
      described_class.backfill_split_by_user_id!
      split.reload.split_by_user_id
    end

    it 'uses a numeric whodunnit' do
      create_version(whodunnit: '7', user_id: 7)

      expect(backfilled_user_id).to eq(7)
    end

    it 'uses the impersonated user from an impersonation whodunnit, not the true user' do
      create_version(whodunnit: '1 as 2', user_id: 1)

      expect(backfilled_user_id).to eq(2)
    end

    it 'falls back to user_id when whodunnit is blank' do
      create_version(whodunnit: nil, user_id: 5)

      expect(backfilled_user_id).to eq(5)
    end

    it "falls back to user_id when whodunnit is 'unauthenticated'" do
      create_version(whodunnit: 'unauthenticated', user_id: 6)

      expect(backfilled_user_id).to eq(6)
    end

    it 'leaves the user nil when there is no version' do
      expect(backfilled_user_id).to be_nil
    end

    it 'leaves the user nil when the version records no user' do
      create_version(whodunnit: nil, user_id: nil)

      expect(backfilled_user_id).to be_nil
    end

    it 'uses the earliest create version' do
      create_version(whodunnit: '8')
      create_version(whodunnit: '9')

      expect(backfilled_user_id).to eq(8)
    end

    it 'ignores HMIS client versions for the same id' do
      create_version(item_type: 'Hmis::Hud::Client', whodunnit: '7')

      expect(backfilled_user_id).to be_nil
    end

    it 'ignores update versions' do
      create_version(event: 'update', whodunnit: '7')

      expect(backfilled_user_id).to be_nil
    end

    it 'leaves a row that already has a user untouched' do
      split.update!(split_by_user_id: 3)
      create_version(whodunnit: '7')

      expect(backfilled_user_id).to eq(3)
    end

    context 'with a real split recorded by paper_trail under impersonation' do
      let(:destination_ds) { create(:destination_data_source) }
      let(:source_ds) { create(:visible_data_source) }
      let(:destination_client) { create(:hud_client, data_source_id: destination_ds.id) }
      let(:source_a) { create(:hud_client, data_source_id: source_ds.id) }
      let(:source_b) { create(:hud_client, data_source_id: source_ds.id) }
      let(:admin) { create(:user) }
      let(:user) { create(:user) }

      before do
        [source_a, source_b].each do |source|
          GrdaWarehouse::WarehouseClient.create!(
            destination_id: destination_client.id,
            source_id: source.id,
            id_in_source: source.PersonalID,
          )
        end
      end

      it 'backfills the impersonated user' do
        PaperTrailHelper.with_paper_trail do
          PaperTrail.request(whodunnit: "#{admin.id} as #{user.id}") do
            destination_client.split([source_a.id], nil, [], user)
          end
        end
        real_split = described_class.find_by!(split_from: destination_client.id)
        real_split.update_columns(split_by_user_id: nil)

        described_class.backfill_split_by_user_id!

        expect(real_split.reload.split_by_user_id).to eq(user.id)
      end
    end
  end
end
