###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Form::DefinitionItemFilter, type: :model do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:project) { create(:hmis_hud_project, data_source: data_source) }

  def group_rule(slug)
    { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => slug }
  end

  def item(link_id, **attrs)
    { 'link_id' => link_id, 'type' => 'DISPLAY', 'text' => 't' }.merge(attrs.stringify_keys)
  end

  def perform(definition, **args)
    described_class.perform(
      definition: definition,
      project: project,
      project_funders: [],
      active_date: Date.current,
      data_source_id: data_source.id,
      definition_id: 1,
      **args,
    )
  end

  before(:each) { allow(Sentry).to receive(:capture_message) }

  it 'does not evaluate a callable of project group slugs when no rule uses projectGroups' do
    loader = -> { raise 'slugs loaded' }

    result = perform({ 'item' => [item('a')] }, project_group_slugs: loader)

    expect(result['item'].map { |i| i['link_id'] }).to eq(['a'])
  end

  it 'evaluates a callable of project group slugs when a rule uses projectGroups' do
    definition = { 'item' => [item('a', custom_rule: group_rule('grp'))] }

    result = perform(definition, project_group_slugs: -> { ['grp'] })

    expect(result['item'].map { |i| i['link_id'] }).to eq(['a'])
  end

  it 'reports an unknown slug that sits in a subtree filtered out before the first projectGroups rule is evaluated' do
    create(:hmis_project_group, data_source: data_source, slug: 'known')
    hidden_rule = { 'variable' => 'projectId', 'operator' => 'EQUAL', 'value' => 'no-such-project' }
    definition = {
      'item' => [
        item('earlier', item: [item('hidden', rule: hidden_rule, item: [item('leaf', custom_rule: group_rule('unknown'))])]),
        item('later', custom_rule: group_rule('known')),
      ],
    }

    perform(definition, project_group_slugs: ['known'])

    expect(Sentry).to have_received(:capture_message).once.with(/'unknown'/, fingerprint: ['hmis-form-unknown-project-group', '1', 'unknown'])
  end

  it 'reports an unknown slug once when several rules name it' do
    definition = {
      'item' => [
        item('a', custom_rule: group_rule('unknown-slug')),
        item('b', custom_rule: group_rule('unknown-slug')),
      ],
    }

    perform(definition, project_group_slugs: [])

    expect(Sentry).to have_received(:capture_message).once.with(/'unknown-slug'/, fingerprint: ['hmis-form-unknown-project-group', '1', 'unknown-slug'])
  end

  it 'runs no query when the project is in every group the rules name' do
    definition = { 'item' => [item('a', custom_rule: group_rule('grp')), item('b', custom_rule: group_rule('other'))] }

    query_count = count_database_queries { perform(definition, project_group_slugs: ['grp', 'other']) }

    expect(query_count).to eq(0)
  end

  it 'hides the item without a report when the named group exists but does not contain the project' do
    create(:hmis_project_group, data_source: data_source, slug: 'grp')
    definition = { 'item' => [item('a', custom_rule: group_rule('grp')), item('b')] }

    result = perform(definition, project_group_slugs: [])

    expect(result['item'].map { |i| i['link_id'] }).to eq(['b'])
    expect(Sentry).not_to have_received(:capture_message)
  end

  it 'shows every ruled item and loads no slugs when there is no project' do
    type_rule = { 'variable' => 'projectType', 'operator' => 'EQUAL', 'value' => 1 }
    definition = { 'item' => [item('a', rule: type_rule), item('b', custom_rule: group_rule('grp'))] }

    result = perform(definition, project: nil, project_group_slugs: -> { raise 'slugs loaded' })

    expect(result['item'].map { |i| i['link_id'] }).to eq(['a', 'b'])
  end

  describe 'when project group slugs are not passed' do
    let(:definition) { { 'item' => [item('a', custom_rule: group_rule('grp'))] } }

    def visible_link_ids
      Array(perform(definition)&.dig('item')).map { |i| i['link_id'] }
    end

    it 'matches a group in the form data source that contains the project' do
      create(:hmis_project_group, data_source: data_source, slug: 'grp').projects << project

      expect(visible_link_ids).to eq(['a'])
    end

    it 'does not match a same-slug group in another data source that contains the project' do
      create(:hmis_project_group, data_source: data_source, slug: 'grp')
      create(:hmis_project_group, data_source: create(:hmis_data_source), slug: 'grp').projects << project

      expect(visible_link_ids).to be_empty
    end
  end
end
