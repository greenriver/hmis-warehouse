###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::Callout, type: :model do
  describe '.parse' do
    it 'reads the type and content of a callout' do
      callout = described_class.parse("\n<p>[!WARNING]\nCareful.</p>\n<p>More.</p>\n")

      expect(callout).to have_attributes(
        type: 'WARNING',
        label: 'Warning',
        content_html: "<p>Careful.</p>\n<p>More.</p>\n",
        error: nil,
      )
    end

    it 'accepts a marker in its own paragraph' do
      callout = described_class.parse("<p>[!NOTE]</p>\n<ul><li>Item</li></ul>")

      expect(callout).to have_attributes(content_html: "\n<ul><li>Item</li></ul>", error: nil)
    end

    it 'returns nil for an ordinary quote' do
      expect(described_class.parse('<p>A quote.</p>')).to be_nil
      expect(described_class.parse('<p>See [!NOTE] here.</p>')).to be_nil
    end

    it 'explains why a callout is invalid' do
      {
        "<p>[!TIP]\nText</p>" => /unknown type/,
        "<p>[!NOTE] Text\nMore</p>" => /must start on the next line/,
        '<p>[!NOTE]</p>' => /has no text/,
      }.each do |quote_html, message|
        expect(described_class.parse(quote_html).error).to match(message)
      end
    end
  end

  describe '.strip_markers' do
    it 'removes markers that start a quoted line, and keeps other text' do
      markdown = "Write `[!NOTE]` first.\n\n> [!NOTE]\n> A note.\n\n    >[!WARNING]\n    > Text."

      expect(described_class.strip_markers(markdown)).
        to eq("Write `[!NOTE]` first.\n\n> \n> A note.\n\n    >\n    > Text.")
    end
  end
end
