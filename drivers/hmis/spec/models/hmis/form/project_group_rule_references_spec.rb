###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Form::ProjectGroupRuleReferences, type: :model do
  def group_rule(slug, operator: 'INCLUDE')
    { 'variable' => 'projectGroups', 'operator' => operator, 'value' => slug }
  end

  def item(link_id, **attrs)
    { 'link_id' => link_id, 'type' => 'DISPLAY', 'text' => 't' }.merge(attrs.stringify_keys)
  end

  it 'returns an empty hash when no item has a rule' do
    expect(described_class.call({ 'item' => [item('a')] })).to eq({})
  end

  it 'collects slugs from custom_rule and rule' do
    document = { 'item' => [item('a', custom_rule: group_rule('one')), item('b', rule: group_rule('two', operator: 'NOT_INCLUDE'))] }
    expect(described_class.call(document)).to eq('one' => ['a'], 'two' => ['b'])
  end

  it 'collects slugs from parts nested in ANY and ALL' do
    nested = {
      'operator' => 'ALL',
      'parts' => [
        group_rule('one'),
        { 'operator' => 'ANY', 'parts' => [group_rule('two'), { 'variable' => 'projectType', 'operator' => 'EQUAL', 'value' => 1 }] },
      ],
    }
    expect(described_class.call({ 'item' => [item('a', custom_rule: nested)] })).to eq('one' => ['a'], 'two' => ['a'])
  end

  it 'collects slugs from items nested under a group item' do
    document = { 'item' => [item('g', type: 'GROUP', item: [item('child', custom_rule: group_rule('one'))])] }
    expect(described_class.call(document)).to eq('one' => ['child'])
  end

  it 'lists every link id that references the same slug' do
    document = { 'item' => [item('a', custom_rule: group_rule('one')), item('b', custom_rule: group_rule('one'))] }
    expect(described_class.call(document)).to eq('one' => ['a', 'b'])
  end

  it 'ignores leaves for other variables' do
    funder_rule = { 'variable' => 'projectFunders', 'operator' => 'INCLUDE', 'value' => 'x' }
    expect(described_class.call({ 'item' => [item('a', custom_rule: funder_rule)] })).to eq({})
  end
end
