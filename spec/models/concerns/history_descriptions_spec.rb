###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HistoryDescriptions do
  def describe_event(klass, event, changes = {})
    klass.describe_changes(instance_double(PaperTrail::Version, event: event), changes)
  end

  {
    UserGroup => 'user group',
    Role => 'role',
    Collection => 'collection',
    Hmis::UserGroup => 'user group',
    Hmis::Role => 'role',
    Hmis::AccessGroup => 'access group',
  }.each do |klass, name|
    describe klass do
      it "names the record '#{name}' for each event" do
        expect(
          [
            describe_event(klass, 'create'),
            describe_event(klass, 'update'),
            describe_event(klass, 'destroy'),
            describe_event(klass, 'other'),
          ],
        ).to eq(
          [
            ["Created #{name}"],
            ["Modified #{name}"],
            ["Deleted #{name}"],
            ["Modified #{name}"],
          ],
        )
      end
    end
  end

  it 'lists changed fields without the record name' do
    expect(describe_event(Hmis::UserGroup, 'update', { 'name' => ['Old', 'New'] })).to eq(['Changed Name: from Old to New'])
  end
end
