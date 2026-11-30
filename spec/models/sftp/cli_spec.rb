###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Sftp::Cli do
  describe 'dir.glob' do
    let(:connection) { described_class.new('sftp.example.com', 'user', keys: ['/tmp/key']) }
    let(:ls_output) do
      <<~OUTPUT
        sftp> cd /outbound
        sftp> ls -1
        rdc_homeless_response.txt
        report.csv
        UPPER.CSV
        report.csv.bak
        reportXcsv
        export_1.zip
        export_12.zip
      OUTPUT
    end

    before do
      status = instance_double(Process::Status, success?: true)
      allow(Open3).to receive(:capture2e).and_return([ls_output, status])
    end

    def glob_names(pattern)
      connection.dir.glob('/outbound', pattern).map(&:name)
    end

    it 'returns every file for *, skipping echoed sftp commands' do
      expect(glob_names('*')).to contain_exactly(
        'rdc_homeless_response.txt',
        'report.csv',
        'UPPER.CSV',
        'report.csv.bak',
        'reportXcsv',
        'export_1.zip',
        'export_12.zip',
      )
    end

    it 'matches the extension case-insensitively and treats . as a literal dot' do
      expect(glob_names('*.csv')).to contain_exactly('report.csv', 'UPPER.CSV')
    end

    it 'matches exactly one character for ?' do
      expect(glob_names('export_?.zip')).to contain_exactly('export_1.zip')
    end
  end
end
