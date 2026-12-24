###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../support/hmis_base_setup'

RSpec.describe Hmis::Form::FormProcessor, type: :model do
  include_context 'hmis base setup'

  describe '#assign_project_group_slugs' do
    let(:e1) { create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: c1) }

    def assigned_slugs(owner)
      processor = described_class.new(owner: owner, project_group_slugs: ['stale'])
      processor.assign_project_group_slugs
      processor.project_group_slugs
    end

    context 'when the project is in groups' do
      before do
        create(:hmis_project_group, data_source: ds1, slug: 'beta', with_projects: [p1])
        create(:hmis_project_group, data_source: ds1, slug: 'alpha', with_projects: [p1])
      end

      it 'assigns the slugs of the assessment project in alphabetical order' do
        assessment = create(:hmis_custom_assessment, enrollment: e1, data_source: ds1)

        expect(assigned_slugs(assessment)).to eq(['alpha', 'beta'])
      end

      it 'assigns the slugs for a WIP enrollment' do
        enrollment = create(:hmis_hud_wip_enrollment, data_source: ds1, project: p1, client: c1)

        expect(assigned_slugs(enrollment)).to eq(['alpha', 'beta'])
      end

      it 'assigns the slugs of a project owner' do
        expect(assigned_slugs(p1)).to eq(['alpha', 'beta'])
      end

      it 'assigns the slugs of the project a funder belongs to' do
        funder = create(:hmis_hud_funder, data_source: ds1, project: p1)

        expect(assigned_slugs(funder)).to eq(['alpha', 'beta'])
      end

      it 'assigns nil for a client, which has no project' do
        e1 # the client is enrolled in the grouped project

        expect(assigned_slugs(c1)).to be_nil
      end

      it 'assigns the current slugs when membership changed after the association loaded' do
        p1.project_groups.load
        create(:hmis_project_group, data_source: ds1, slug: 'gamma', with_projects: [p1])

        expect(assigned_slugs(p1)).to eq(['alpha', 'beta', 'gamma'])
      end
    end

    it 'leaves out deleted groups, groups without a slug, and groups from other projects or data sources' do
      create(:hmis_project_group, data_source: ds1, slug: 'member', with_projects: [p1])
      other_project = create(:hmis_hud_project, data_source: ds1, organization: o1)
      create(:hmis_project_group, data_source: ds1, slug: 'not-a-member', with_projects: [other_project])
      create(:hmis_project_group, data_source: ds1, slug: nil, with_projects: [p1])

      deleted = create(:hmis_project_group, data_source: ds1, slug: 'deleted', with_projects: [p1])
      deleted.destroy!

      # The factory only joins projects from the group's own data source.
      foreign = create(:hmis_project_group, data_source: create(:hmis_data_source), slug: 'foreign')
      foreign.projects << p1

      joined_group_ids = p1.class.connection.select_values(
        "SELECT hmis_project_group_id FROM hmis_project_project_groups WHERE project_id = #{p1.id}",
      )
      expect(joined_group_ids).to include(deleted.id, foreign.id)
      expect(assigned_slugs(p1)).to eq(['member'])
    end

    it 'leaves the slugs nil when a processor is saved without a form submission' do
      create(:hmis_project_group, data_source: ds1, slug: 'alpha', with_projects: [p1])

      expect(create(:hmis_form_processor, owner: e1).reload.project_group_slugs).to be_nil
    end

    it 'assigns an empty array when the project is in no group' do
      expect(assigned_slugs(e1)).to eq([])
    end
  end
end
