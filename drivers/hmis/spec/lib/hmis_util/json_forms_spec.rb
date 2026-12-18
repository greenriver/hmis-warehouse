###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisUtil::JsonForms do
  let!(:data_source) { create(:hmis_data_source) }

  RSpec.shared_context 'a seeded form' do |role:, identifier: role.to_s.downcase|
    it "creates a published form definition for #{role}" do
      expect(Hmis::Form::Definition.where(role: role).count).to eq(1), "Expected 1 definition for role #{role}"
      definition = Hmis::Form::Definition.where(role: role).sole
      expect(definition.published?).to be(true), "Definition for #{identifier} is not published"
      expect(definition.managed_in_version_control).to be(true), "Definition for #{identifier} is not managed in version control"
      expect(definition.identifier).to eq(identifier), "Definition for #{identifier} has incorrect identifier"
      expect(definition.definition['item'].count).to be > 0, "Definition for #{identifier} has no items"
    end
  end

  RSpec.shared_context 'a default system form' do |role:, identifier: role.to_s.downcase|
    let(:instances) { Hmis::Form::Instance.where(definition_identifier: identifier) }

    it "creates a default system instance for #{role}" do
      expect(instances.size).to eq(1), "Expected 1 instance for identifier #{identifier}"
      instance = instances.sole
      expect(instance.system).to be(true), "Instance for #{identifier} is not a system instance"
      expect(instance.active).to be(true), "Instance for #{identifier} is not active"

      # Check for "default" which means there is no project/funder applicability
      expect(Hmis::Form::Instance.defaults.with_role(role)).to include(instance), "Instance for #{identifier} is not a default instance"
    end
  end

  describe '#seed_all' do
    describe 'read-only validations for production-like options' do
      # could be optimized further, couldn't use before:all because of needing Rails.env mock
      include_context 'hmis json forms seed' # seeds forms before(:all)

      # Each system role (PROJECT, ORGANIZATION, CLIENT, etc.) should have exactly 1 form and 1 default system instance
      Hmis::Form::Definition::SYSTEM_FORM_ROLES.each do |role|
        it_behaves_like 'a seeded form', role: role
        it_behaves_like 'a default system form', role: role
      end

      # Each assessment role (INTAKE, EXIT, UPDATE, ANNUAL) should have exactly 1 form and 1 default system instance
      Hmis::Form::Definition::ASSESSMENT_FORM_ROLES.excluding(:CUSTOM_ASSESSMENT, :POST_EXIT).each do |role|
        it_behaves_like 'a seeded form', role: role, identifier: "base-#{role.to_s.downcase}"
        it_behaves_like 'a default system form', role: role, identifier: "base-#{role.to_s.downcase}"
      end

      # Each static role (FORM_RULE, PROJECT_CONFIG, etc.) should have exactly 1 form. Static forms do not have instances.
      # FORM_DEFINITION is deprecated: its JSON was removed, so it is no longer seeded.
      Hmis::Form::Definition::STATIC_FORM_ROLES.excluding(:FORM_DEFINITION).each do |role|
        it_behaves_like 'a seeded form', role: role
      end

      # The HUD Service form (SERVICE) should have exactly 1 form. System instances are created by HudComplianceFormInstanceMaintainer (see hud_compliance_form_instance_maintainer_spec).
      it_behaves_like 'a seeded form', role: :SERVICE

      # The Current Living Situation form (CURRENT_LIVING_SITUATION) should have exactly 1 form and system rules for the default form
      it_behaves_like 'a seeded form', role: :CURRENT_LIVING_SITUATION
      it 'loads system instance rules for CURRENT_LIVING_SITUATION default form' do
        expected_specs = HudHelper.util.current_living_situation_funder_applicability_requirements
        rules = Hmis::Form::Instance.active.system.
          with_role(:CURRENT_LIVING_SITUATION).
          where(definition_identifier: 'current_living_situation')
        expect(rules.count).to eq(expected_specs.size)
        expect(rules).to all(be_system)
        actual_specs = rules.map { |r| r.slice(:project_type, :funder).compact_blank.symbolize_keys }.to_set
        expect(actual_specs).to eq(expected_specs.to_set)

        # should not create any non-system rules
        expect(Hmis::Form::Instance.not_system.with_role(:CURRENT_LIVING_SITUATION).count).to eq(0)
      end

      # Each HUD occurrence point form (Move-in Date, Date of Engagement, PATH Status) should have exactly 1 form and at least 1 system instance
      ['move_in_date', 'date_of_engagement', 'path_status'].each do |identifier|
        it "creates occurrence point form for #{identifier}" do
          scope = Hmis::Form::Definition.where(role: :OCCURRENCE_POINT, identifier: identifier)
          expect(scope.count).to eq(1)
          definition = scope.sole
          expect(definition.published?).to be(true)
          expect(definition.managed_in_version_control).to be(true)
          expect(definition.identifier).to eq(identifier)
        end

        it "creates system instance rules for #{identifier}" do
          rules = Hmis::Form::Instance.system.active.where(definition_identifier: identifier)
          expect(rules.count).to be >= 1
        end
      end
    end

    it 'does not create duplicates when run multiple times' do
      json_forms = described_class.new(data_source_id: data_source.id)
      expect { json_forms.seed_all }.to change(Hmis::Form::Definition, :count).and change(Hmis::Form::Instance, :count)
      expect { json_forms.seed_all }.to not_change(Hmis::Form::Definition, :count).and not_change(Hmis::Form::Instance, :count)
    end

    it 'updates existing forms when definitions change' do
      described_class.new(data_source_id: data_source.id).seed_all

      # Get a form and modify its definition in memory
      client_form = Hmis::Form::Definition.find_by(identifier: 'client', role: :CLIENT)
      original_definition = client_form.definition.deep_dup

      # Simulate a change by modifying the definition
      modified_definition = original_definition.deep_dup
      modified_definition['item'] ||= []
      modified_definition['item'] << {
        'link_id' => 'test_field',
        'type' => 'STRING',
        'text' => 'Test Field Added',
      }

      # Manually update the database to simulate a file change
      client_form.update!(definition: modified_definition)
      client_form.reload

      # Verify the change was made
      expect(client_form.definition['item'].any? { |item| item['link_id'] == 'test_field' }).to be true

      # Run seed_all again - it should revert to the original definition
      expect { described_class.new(data_source_id: data_source.id).seed_all }.
        to not_change(Hmis::Form::Definition, :count).
        and not_change(Hmis::Form::Instance, :count)

      client_form.reload
      expect(client_form.definition['item'].none? { |item| item['link_id'] == 'test_field' }).to be true
    end

    it 'loads test form data when env_key is test' do
      expect do
        described_class.new(env_key: 'test', data_source_id: data_source.id).seed_all
      end.to change(Hmis::Form::Definition.where(role: :CUSTOM_ASSESSMENT, identifier: 'cls_assessment'), :count).from(0).to(1)
    end

    it 'does not seed custom assessments in production' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))
      expect do
        described_class.new(env_key: 'test', generate_cdeds: false, data_source_id: data_source.id).seed_all
      end.to not_change(Hmis::Form::Definition.where(role: :CUSTOM_ASSESSMENT), :count).from(0)
    end

    it 'does not load test form data when env_key is not test' do
      expect do
        described_class.new(env_key: 'qa_hmis', data_source_id: data_source.id).seed_all
      end.to not_change(Hmis::Form::Definition.where(role: :CUSTOM_ASSESSMENT, identifier: 'cls_assessment'), :count).from(0)
    end
  end

  describe 'env_key (client/environment override)' do
    it 'loads client-specific form definitions when env_key is set' do
      expect do
        described_class.new(env_key: 'allegheny', data_source_id: data_source.id).seed_all
      end.to change(Hmis::Form::Definition.where(role: :CE_REFERRAL_STEP, identifier: 'change_provider_outcome'), :count).from(0).to(1)
    end

    it 'applies client-specific patches to form definitions when env_key is set' do
      described_class.new(env_key: 'allegheny', data_source_id: data_source.id).seed_all

      client_form = Hmis::Form::Definition.managed_in_version_control.where(role: :CLIENT).sole
      expect(client_form).to be_present
      expect(client_form.definition.to_json).to include('mci_clearance')
    end

    # Client environments can replace default layouts (e.g. az/assessments), so each one must still pass HUD validation on seed.
    # generate_cdeds is off because the test database has no CDEDs, and az repeats a custom_field_key within one form.
    env_keys = Rails.root.join(HmisUtil::JsonForms::DATA_DIR).children.select(&:directory?).map { |dir| dir.basename.to_s }.excluding('default', 'static').sort
    env_keys.each do |env_key|
      it "seeds the #{env_key} environment" do
        expect do
          described_class.new(env_key: env_key, generate_cdeds: false, data_source_id: data_source.id).seed_all
        end.to change(Hmis::Form::Definition.where(role: :INTAKE), :count).from(0).to(1)
      end
    end

    it 'applies AZ disability table labels to every HUD assessment' do
      described_class.new(env_key: 'az', data_source_id: data_source.id).seed_all

      [:INTAKE, :UPDATE, :ANNUAL, :EXIT].each do |role|
        definition = Hmis::Form::Definition.managed_in_version_control.
          where(identifier: "base-#{role.to_s.downcase}", role: role).sole
        items = {}
        definition.walk_definition_nodes { |node| items[node['link_id']] = node }

        expect(items.fetch('disability_table')['column_labels']).to eq(['Disabling Condition', 'Indefinite and Impairs']), "Expected column labels on #{role}"
        expect(items.fetch('disability_info')['text']).to include("Select YES to 'Indefinite and Impairs'"), "Expected directions text on #{role}"
        ['q_4_05_A', 'q_4_07_A', 'q_4_09_A', 'q_4_10_A'].each do |link_id|
          expect(items.fetch(link_id)['text']).to eq('Indefinite and Impairs'), "Expected mobile label for #{link_id} on #{role}"
        end
      end
    end
  end

  describe 'patches result in universal item visibility' do
    # Walks a form definition tree and returns all present link_ids
    def all_link_ids(tree)
      ids = []
      walker = lambda do |node|
        ids << node['link_id'] if node['link_id'].present?
        node['item']&.each { |child| walker.call(child) }
      end
      walker.call(tree)
      ids
    end

    def visible_link_ids(definition, project)
      filtered = Hmis::Form::DefinitionItemFilter.perform(
        definition: definition.definition.deep_dup,
        project: project,
        project_funders: [],
        active_date: Date.current,
      )
      all_link_ids(filtered)
    end

    it 'enable_everything_patch (qa_hmis) collects income_and_sources for any project type' do
      described_class.new(env_key: 'qa_hmis', data_source_id: data_source.id).seed_all

      intake_definition = Hmis::Form::Definition.managed_in_version_control.
        where(identifier: 'base-intake', role: :INTAKE).sole

      # A representative sample of project types, including ones with HUD rule exclusions elsewhere in the form
      [1, 2, 3, 4, 8, 13].each do |project_type|
        project = create(:hmis_hud_project, project_type: project_type)
        expect(visible_link_ids(intake_definition, project)).to include('income_and_sources'), "Expected income_and_sources to be visible for project_type #{project_type}"
      end
    end
  end

  describe 'fragment resolution' do
    it 'keeps R4, R5, and R6 together in the default Employment & Education section' do
      described_class.new(data_source_id: data_source.id).seed_all

      intake_form = Hmis::Form::Definition.where(identifier: 'base-intake', role: :INTAKE).sole
      group = nil
      intake_form.walk_definition_nodes { |node| group = node if node['link_id'] == 'employment_education' }
      expect(group['item'].map { |child| child['link_id'] }).to eq(['R4', 'R5', 'R6'])
    end

    it 'resolves fragments in form definitions (smoke-test)' do
      described_class.new(data_source_id: data_source.id).seed_all

      # Find a form that uses fragments (like intake assessment)
      intake_form = Hmis::Form::Definition.where(identifier: 'base-intake', role: :INTAKE).sole
      expect(intake_form).to be_present

      # The definition should not contain fragment references after loading
      definition_json = intake_form.definition.to_json
      expect(definition_json).not_to include('"fragment"')
    end
  end

  describe 'generate_cdeds' do
    # cls_assessment (form_data/test/custom_assessments/cls_assessment.json) has a field with custom_field_key: custom_cls_test_note
    let(:cls_cded_scope) do
      Hmis::Hud::CustomDataElementDefinition.where(key: 'custom_cls_test_note', owner_type: 'Hmis::Hud::CustomAssessment', data_source_id: data_source.id)
    end

    before(:each) do
      cls_cded_scope.delete_all
    end

    it 'generates custom_cls_test_note CDED when loading cls_assessment with generate_cdeds: true' do
      expect(cls_cded_scope.count).to eq(0)

      described_class.new(env_key: 'test', generate_cdeds: true, data_source_id: data_source.id).seed_all

      expect(cls_cded_scope.count).to eq(1)
      expect(cls_cded_scope.sole.key).to eq('custom_cls_test_note')
    end

    it 'does nothing if CDED already exists when loading cls_assessment again with generate_cdeds: true' do
      described_class.new(env_key: 'test', generate_cdeds: true, data_source_id: data_source.id).seed_all
      expect(cls_cded_scope.count).to eq(1)

      described_class.new(env_key: 'test', generate_cdeds: true, data_source_id: data_source.id).seed_all

      expect(cls_cded_scope.count).to eq(1)
    end

    it 'does not generate custom_cls_test_note CDED when loading cls_assessment with generate_cdeds: false' do
      described_class.new(env_key: 'test', generate_cdeds: false, data_source_id: data_source.id).seed_all

      expect(cls_cded_scope.count).to eq(0)
    end
  end
end
