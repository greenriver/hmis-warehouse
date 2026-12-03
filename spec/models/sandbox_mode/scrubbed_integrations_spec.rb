###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'aws-sdk-sns'

# Each example builds a row that would start partner traffic, runs the scrub,
# then calls the scheduled entry point.
RSpec.describe 'Scheduled integrations after SandboxMode::Scrubber' do
  let(:scrub) { SandboxMode::Scrubber.new.run! }

  it 'creates no CSG Engage report on the scheduled run' do
    travel_to Time.zone.local(2026, 6, 1, 4, 30) do
      create(:csg_engage_agency)
      MaReports::CsgEngage::Credential.create!(username: '', active: true, endpoint: 'https://csg.example', additional_headers: { 'hour' => 4 }, slug: 'csg_engage_endpoint', password: 'live')
      scrub

      expect { MaReports::CsgEngage::Report.run_if_ready }.not_to change(MaReports::CsgEngage::Report, :count)
    end
  end

  it 'leaves no Built for Zero credential to submit with' do
    BuiltForZeroReport::Credential.create!(username: 'u', password: 'live', active: true)
    scrub

    expect(BuiltForZeroReport::Credential.exists?).to be(false)
  end

  it 'leaves no Eccovia fetch, LFTP sync, or recurring export for the scheduled tasks' do
    EccoviaData::Fetch.create!(credentials: EccoviaData::Credential.create!(username: 'u', password: 'p', active: true), active: true)
    GrdaWarehouse::LftpS3Sync.create!(ftp_host: 'ftp.partner.example', ftp_user: 'someone', ftp_pass: 'live', ftp_path: '/in', data_source: create(:source_data_source))
    create(:recurring_hmis_export)
    scrub

    counts = [
      EccoviaData::Fetch.count,
      GrdaWarehouse::LftpS3Sync.count,
      GrdaWarehouse::Tasks::ProcessRecurringHmisExports.new.recurring_exports_scope.count,
    ]
    expect(counts).to eq([0, 0, 0])
  end

  it 'sends no pending SMS' do
    sns = instance_double(Aws::SNS::Client, publish: nil)
    allow(sns).to receive(:check_if_phone_number_is_opted_out).and_return(Aws::SNS::Types::CheckIfPhoneNumberIsOptedOutResponse.new(is_opted_out: false))
    allow(Aws::SNS::Client).to receive(:new).and_return(sns)
    topic = TextMessage::Topic.create!(arn: 'arn:aws:sns:us-east-1:1:t', active_topic: true, send_hour: nil)
    subscriber = TextMessage::TopicSubscriber.create!(topic: topic, phone_number: '6175550123', subscribed_at: 1.day.ago)
    message = TextMessage::Message.create!(topic: topic, topic_subscriber: subscriber, send_on_or_after: Date.current, content: 'reminder')
    scrub

    TextMessage::Message.send_pending!

    expect(message.reload.sent_at).to be_nil
    expect(sns).not_to have_received(:publish)
  end
end
