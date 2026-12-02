###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'performance_measurement/warehouse_reports/reports/pdf_footer', type: :view do
  let(:footer) { Nokogiri::HTML.fragment(render(template: 'performance_measurement/warehouse_reports/reports/pdf_footer')) }

  it 'contains the page number placeholders Chromium fills in' do
    expect(footer.css('.footer .pageNumber').size).to eq(1)
    expect(footer.css('.footer .totalPages').size).to eq(1)
  end

  it 'does not inline scripts, external stylesheets, or SVG sprites' do
    expect(footer.css('script, link, svg')).to be_empty
    expect(footer.to_html.bytesize).to be < 2_000
  end
end
