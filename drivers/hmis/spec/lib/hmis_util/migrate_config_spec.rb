###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../support/hmis_base_setup'

RSpec.describe HmisUtil::MigrateConfig do
  include_context 'hmis base setup'

  let!(:definition) { create(:hmis_form_definition, data_source: ds1, status: :published, role: :CUSTOM_ASSESSMENT, identifier: 'migrate-config-form') }
  let(:output_path) { Rails.root.join('tmp', "migrate_config_spec_#{SecureRandom.hex(4)}.json").to_s }

  after { FileUtils.rm_f(output_path) }

  def exported_instances
    described_class.new.write_config(output_path, data_source_id: ds1.id)
    JSON.parse(File.read(output_path)).fetch('instances')
  end

  def create_rule(entity)
    create(:hmis_form_instance, definition: definition, data_source: ds1, entity: entity, active: true)
  end

  describe '#write_config' do
    it 'exports project and organization rules with HUD ids and leaves out group and soft-deleted project rules' do
      deleted_project = create(:hmis_hud_project, data_source: ds1, organization: o1, user: u1)
      group = create(:hmis_project_group, data_source: ds1, with_projects: [p1])
      create_rule(p1)
      create_rule(o1)
      create_rule(group)
      create_rule(deleted_project)
      deleted_project.destroy!

      instances = nil
      expect { instances = exported_instances }.to output(/(?=.*Hmis::ProjectGroup)(?=.*Hmis::Hud::Project)/m).to_stdout

      expect(instances.map { |i| i.slice('project_hud_id', 'org_hud_id') }).to contain_exactly(
        { 'project_hud_id' => p1.project_id, 'org_hud_id' => nil },
        { 'project_hud_id' => nil, 'org_hud_id' => o1.organization_id },
      )
    end
  end
end
