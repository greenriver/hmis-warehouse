###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvTwentyTwentySix::Tasks::UpgradeRecurringExports do
  describe '.upgrade!' do
    let(:user) { create(:user) }

    it 'updates version from 2024 to 2026 while preserving other options' do
      export = create(
        :recurring_hmis_export,
        user: user,
        options: {
          version: '2024',
          start_date: '2024-01-01',
          end_date: '2024-12-31',
          project_ids: [1, 2, 3],
        },
      )

      described_class.upgrade!

      export.reload
      expect(export.options['version']).to eq('2026')
      expect(export.options['start_date']).to eq('2024-01-01')
      expect(export.options['end_date']).to eq('2024-12-31')
      expect(export.options['project_ids']).to eq([1, 2, 3])
    end

    it 'does not update exports already on version 2026' do
      export = create(
        :recurring_hmis_export,
        user: user,
        options: { version: '2026' },
      )

      expect do
        described_class.upgrade!
      end.not_to(change { export.reload.updated_at })
    end

    it 'leaves an export on a later version unchanged' do
      export = create(
        :recurring_hmis_export,
        user: user,
        options: { version: '2028' },
      )

      expect do
        described_class.upgrade!
      end.not_to(change { export.reload.attributes })
      expect(export.options['version']).to eq('2028')
    end

    it 'updates all 2024 exports in a batch' do
      export1 = create(:recurring_hmis_export, user: user, options: { version: '2024' })
      export2 = create(:recurring_hmis_export, user: user, options: { version: '2024' })
      export3 = create(:recurring_hmis_export, user: user, options: { version: '2026' })

      described_class.upgrade!

      expect(export1.reload.options['version']).to eq('2026')
      expect(export2.reload.options['version']).to eq('2026')
      expect(export3.reload.options['version']).to eq('2026')
    end

    it 'keeps updated_at so an export that has never run is not held back a day' do
      export = create(:recurring_hmis_export, user: user, options: { version: '2024' })
      export.update_column(:updated_at, 2.days.ago)

      expect do
        described_class.upgrade!
      end.not_to(change { export.reload.updated_at })
      expect(export.options['version']).to eq('2026')
      expect(export.should_run?).to be(true)
    end

    context 'when one export fails validation' do
      # A zip password with no encryption type is invalid, so this row is saved without validation
      let!(:invalid_export) do
        build(:recurring_hmis_export, user: user, options: { version: '2024' }, zip_password: 'secret', encryption_type: nil).
          tap { |export| export.save!(validate: false) }
      end
      let!(:valid_export) { create(:recurring_hmis_export, user: user, options: { version: '2022' }) }

      before do
        allow(Sentry).to receive(:capture_exception_with_info)
        allow(described_class).to receive(:send_single_notification)
      end

      it 'reports the failure to Sentry and upgrades the exports after it' do
        described_class.upgrade!

        expect(valid_export.reload.options['version']).to eq('2026')
        expect(invalid_export.reload.options['version']).to eq('2024')
        expect(Sentry).to have_received(:capture_exception_with_info).once.with(
          instance_of(ActiveRecord::RecordInvalid),
          "RecurringHmisExport #{invalid_export.id} could not be upgraded to 2026",
          { recurring_hmis_export_id: invalid_export.id },
        )
      end

      it 'lists the failed export in the notification' do
        described_class.upgrade!

        expect(described_class).to have_received(:send_single_notification).with(
          "Updated 1 recurring HMIS exports to 2026. Could not update 1, review in Sentry: #{invalid_export.id}",
          'UpgradeRecurringExports',
        )
      end
    end

    ['2022', '2024'].each do |legacy_version|
      it "moves a #{legacy_version} export to 2026 and schedules the FY2026 export job" do
        export = create(
          :recurring_hmis_export,
          :with_s3_settings,
          user: user,
          options: {
            version: legacy_version,
            start_date: 2.weeks.ago.to_date.iso8601,
            end_date: 1.week.ago.to_date.iso8601,
            hash_status: 4,
            project_ids: [],
          },
        )

        described_class.upgrade!
        export.reload

        expect(export.options['version']).to eq('2026')
        expect(export.options['hash_status']).to eq(4)
        expect([export.s3_region, export.s3_bucket]).to eq(['us-east-1', 'test-bucket'])

        expect { export.run }.to have_enqueued_job(HmisCsvTwentyTwentySix::ExportJob).
          with(hash_including(version: '2026', hash_status: 4, recurring_hmis_export_id: export.id), report_url: nil)
      end
    end
  end

  it 'runs from the TaskQueue key' do
    export = create(:recurring_hmis_export, options: { version: '2022' })
    task = TaskQueue.create!(task_key: :hmis_twenty_twenty_six_upgrade_recurring_exports_from_retired_versions, queued_at: Time.current)

    task.run!

    expect(task.reload.completed_at).to be_present
    expect(export.reload.options['version']).to eq('2026')
  end
end
