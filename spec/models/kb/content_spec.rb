###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Checks the real files in kb/. The rules are specified in content_validator_spec.rb.
RSpec.describe 'Knowledge base content', type: :model do
  it 'has only valid files' do
    errors = Kb::ContentValidator.new.errors

    expect(errors).to be_empty, "Invalid help files (see docs/features/warehouse/kb.md):\n#{errors.join("\n")}"
  end

  it 'can be read by the lookup' do
    library = Kb::Library.new(portal: 'warehouse')

    expect { library.all }.not_to raise_error
    expect { library.categories }.not_to raise_error
  end

  it 'can be rendered' do
    library = Kb::Library.new(portal: 'warehouse')

    library.all.each do |entry|
      html = Kb::EntryMarkdown.render(
        entry,
        slugs: library.slugs,
        image_paths: library.image_paths,
        portal: 'warehouse',
      )
      expect(html).to be_present, entry.slug
    end
  end
end
