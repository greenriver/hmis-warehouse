###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Reporting::Hud::RunReportJob, type: :job do
  let(:report_name) { 'Some HUD Report' }
  let(:job) { described_class.new }
  let(:report) { create(:hud_reports_report_instance, report_name: report_name, state: 'Waiting', manual: true) }

  def start_reports(count)
    create_list(:hud_reports_report_instance, count, report_name: report_name, state: 'Started', manual: true)
  end

  def requeued?(for_report = report)
    job.send(:check_and_requeue_for_running, for_report, 'SomeGenerator')
  end

  before { allow(job).to receive(:requeue_at) }

  it 'runs while one other report of the type is running' do
    start_reports(1)
    expect(requeued?).to be false
  end

  it 'requeues once two others are running (default)' do
    start_reports(2)
    expect(requeued?).to be true
  end

  it 'ignores reports of other types' do
    create_list(:hud_reports_report_instance, 2, report_name: 'Another Report', state: 'Started', manual: true)
    expect(requeued?).to be false
  end

  it 'does not count a retried report against itself' do
    retried = start_reports(1).first
    expect(requeued?(retried)).to be false
  end

  context 'with HUD_REPORT_MAX_CONCURRENT_PER_TYPE=3' do
    before { stub_const('ENV', ENV.to_h.merge('HUD_REPORT_MAX_CONCURRENT_PER_TYPE' => '3')) }

    it 'runs a third report' do
      start_reports(2)
      expect(requeued?).to be false
    end

    it 'requeues a fourth' do
      start_reports(3)
      expect(requeued?).to be true
    end
  end
end
