###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'models/datalab_testkit_context'

# Builds the testkit fixpoints for test_kit_fixpoints.yml, which runs this spec with no fixpoint
# files present. When the fixpoints already exist (a normal CI run), there is nothing to build,
# so skip the multi-minute restore that would otherwise be thrown away.
RSpec.describe 'Empty test to load fixpoints' do
  include_context 'datalab testkit context'
  before(:all) do
    @build_fixpoints = !fixpoints_exist?
    setup if @build_fixpoints
  end

  after(:all) do
    cleanup if @build_fixpoints
  end

  it 'Always Passes' do
    expect(true).to be true
  end
end
