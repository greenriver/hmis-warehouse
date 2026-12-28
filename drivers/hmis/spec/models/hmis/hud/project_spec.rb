###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../support/hmis_base_setup'

RSpec.describe Hmis::Hud::Project, type: :model do
  let!(:data_source) { create :hmis_primary_data_source }
  let!(:project) { create :hmis_hud_project, data_source: data_source }
  let!(:client) { create :hmis_hud_client, data_source: data_source }
  let!(:enrollment) { create(:hmis_hud_enrollment, project: project, client: client, data_source: data_source) }

  describe '#destroy' do
    # Create dependent records to ensure they are destroyed when the project is destroyed
    let!(:project_coc) { create(:hmis_hud_project_coc, project: project, data_source: data_source) }
    let!(:funder) { create(:hmis_hud_funder, project: project, data_source: data_source) }
    let!(:inventory) { create(:hmis_hud_inventory, project: project, data_source: data_source) }
    let!(:unit) { create(:hmis_unit, project: project) }
    let!(:opportunity) { create(:hmis_ce_opportunity, unit: unit) }
    let!(:referral) { create(:hmis_ce_referral, opportunity: opportunity, data_source: project.data_source) }
    let!(:outgoing_referral) { create(:hmis_ce_referral, source_enrollment: enrollment) }
    let!(:ce_match_rule) { create(:hmis_ce_eligibility_requirement, owner: project) }

    it 'preserves shared data after destroy' do
      project.destroy!
      project.reload

      [
        :data_source,
        :organization,
        :user,
      ].each do |assoc|
        expect(project.send(assoc)).to be_present, "expected #{assoc} to be present"
      end

      # client should still be present
      expect(client.reload).not_to be_deleted
    end

    it 'destroys dependent data' do
      dependent_associations = [
        :enrollments,
        :project_cocs,
        :inventories,
        :funders,
        :units,
        :ce_opportunities,
        :ce_referrals,
        :ce_match_rules,
        :outgoing_ce_referrals,
      ]
      dependent_associations.each do |assoc|
        expect(project.send(assoc)).to be_present, "expected #{assoc} to be present"
      end

      project.destroy!
      project.reload

      dependent_associations.each do |assoc|
        expect(project.send(assoc)).not_to be_present, "expected #{assoc} not to be present"
      end

      [enrollment, project_coc, funder, inventory, unit, referral, outgoing_referral, ce_match_rule].each do |record|
        expect(record.reload).to be_deleted, "expected #{record.class.name} to be deleted"
      end
      # special case for opportunity, it is closed rather than deleted due to the before_destroy callback on the unit
      expect(opportunity.reload.status).to eq('closed')
    end
  end

  describe '#allows_same_day_exit?' do
    [
      [0, nil, false, 'ES Entry/Exit'],
      [1, nil, false, 'ES NbN'],
      [2, nil, false, 'TH'],
      [3, nil, false, 'PSH'],
      [4, nil, true, 'Street Outreach'],
      [6, nil, true, 'Services Only'],
      [8, nil, false, 'Safe Haven'],
      [13, 1, true, 'RRH Services Only'],
      [13, 2, false, 'RRH Housing with or without services'],
    ].each do |project_type, rrh_sub_type, expected, label|
      it "is #{expected} for #{label}" do
        project = build(:hmis_hud_project, data_source: data_source, project_type: project_type, rrh_sub_type: rrh_sub_type)
        expect(project.allows_same_day_exit?).to eq(expected)
      end
    end
  end

  describe 'data_collection_features' do
    let(:role) { :CURRENT_LIVING_SITUATION }

    def selected_instances
      res = project.data_collection_features.find { |os| os.role == role.to_s }
      return [] unless res.present?

      [res.instance]
    end

    it 'returns none if none' do
      expect(selected_instances.size).to eq(0)
    end

    it 'returns none if form is draft' do
      create(:hmis_form_definition, role: role, identifier: 'draft-form', status: :draft, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, definition_identifier: 'draft-form', data_source: data_source)
      expect(selected_instances.size).to eq(0)
    end

    context 'if the form is retired' do
      let!(:retired_def) { create(:hmis_form_definition, role: role, identifier: 'fully-retired-form', status: :retired, data_source: data_source) }
      let!(:retired_inst) { create(:hmis_form_instance, role: role, entity: nil, definition_identifier: 'fully-retired-form', data_source: data_source) }

      it 'returns nothing' do
        expect(selected_instances.size).to eq(0)
      end

      context 'and there is historical data' do
        let!(:cls) { create(:hmis_current_living_situation, data_source: project.data_source, client: enrollment.client, user: project.user, enrollment: enrollment) }

        it 'returns a legacy feature if there is historical data' do
          data_collection_feature = project.data_collection_features.find { |os| os.role == role.to_s }
          expect(data_collection_feature.legacy).to be_truthy
        end
      end
    end

    it 'chooses default instance, prefers active > inactive' do
      default_inst = create(:hmis_form_instance, role: role, entity: nil, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, active: false, data_source: data_source) # not chosen

      expect(selected_instances).to contain_exactly(default_inst)
    end

    it 'chooses more specific instance (project type > default)' do
      create(:hmis_form_instance, role: role, entity: nil, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, active: false, data_source: data_source)
      inst_for_project_type = create(:hmis_form_instance, role: role, entity: nil, project_type: project.project_type, data_source: data_source)

      expect(selected_instances).to contain_exactly(inst_for_project_type)
    end

    it 'chooses more specific instance (project > project type > default)' do
      create(:hmis_form_instance, role: role, entity: nil, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, active: false, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, project_type: project.project_type, data_source: data_source)
      inst_for_project = create(:hmis_form_instance, role: role, entity: project, data_source: data_source)
      expect(selected_instances).to contain_exactly(inst_for_project)
    end

    it 'tie-breaks on date updated' do
      create(:hmis_form_instance, role: role, entity: nil, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, active: false, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: nil, project_type: project.project_type, data_source: data_source)
      inst_for_project = create(:hmis_form_instance, role: role, entity: project, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: project, updated_at: inst_for_project.updated_at - 1.day, data_source: data_source)
      expect(selected_instances).to contain_exactly(inst_for_project)
    end

    it 'returns more specific instance, even if 2 have different data_collected_about values' do
      create(:hmis_form_instance, role: role, entity: nil, data_source: data_source)
      inst_for_project = create(:hmis_form_instance, role: role, entity: project, data_source: data_source)
      create(:hmis_form_instance, data_collected_about: 'HOH', role: role, entity: nil, project_type: project.project_type, data_source: data_source)

      expect(selected_instances).to contain_exactly(inst_for_project)
    end
  end

  describe 'data_collection_features for Services' do
    let(:role) { :SERVICE }
    let!(:csc) { create(:hmis_custom_service_category, name: 'Test Service Category', data_source: project.data_source) }
    let!(:cst) { create(:hmis_custom_service_type, name: 'Custom Type', custom_service_category: csc, data_source: project.data_source) }

    # cruft: cst in another data source that should not be returned
    let!(:other_ds) { create(:hmis_data_source) }
    let!(:other_cst) { create(:hmis_custom_service_type, name: 'Other DS Custom Type', data_source: other_ds) }
    let!(:other_instance) { create(:hmis_form_instance, role: role, entity: nil, custom_service_type: other_cst, data_source: other_ds) }

    def selected_instance
      object = project.data_collection_features.find { |os| os.role == role.to_s }
      # Always make sure the service type picklist matches. If the service feature is "enabled", there should be something in the picklist.
      expect(Types::Forms::PickListOption.available_service_types_picklist(project).size).to eq(object.present? ? 1 : 0)

      object&.instance
    end

    it 'returns none if none' do
      expect(selected_instance).to be_nil
    end

    it 'chooses instance specified by category' do
      instance = create(:hmis_form_instance, role: role, entity: nil, custom_service_category: csc, data_source: data_source)
      expect(selected_instance).to eq(instance)
    end

    it 'does not return inactive service types' do
      instance = create(:hmis_form_instance, role: role, entity: nil, custom_service_type: cst, data_source: data_source)
      pick_list_options = Types::Forms::PickListOption.available_service_types_picklist(project)
      expect(pick_list_options.size).to eq(1)
      expect(pick_list_options[0][:label]).to eq('Custom Type')
      instance.active = false
      instance.save!
      pick_list_options = Types::Forms::PickListOption.available_service_types_picklist(project)
      expect(pick_list_options).to be_empty
    end

    it 'does not return service types that only have unpublished forms' do
      # Form is "active," but it is not published. The service type should not be considered available
      instance = create(:hmis_form_instance, role: role, entity: nil, custom_service_type: cst, data_source: data_source)
      instance.definition.update!(status: :retired)

      pick_list_options = Types::Forms::PickListOption.available_service_types_picklist(project)
      expect(pick_list_options).to be_empty
    end
  end

  describe 'occurrence_point_form_instances' do
    let(:role) { :OCCURRENCE_POINT }

    def selected_instances
      project.occurrence_point_form_instances
    end

    it 'returns none if none' do
      expect(selected_instances.size).to eq(0)
    end

    it 'does not return inactive instance' do
      create(:hmis_form_instance, role: role, entity: project, active: false, data_source: data_source)

      expect(selected_instances.size).to eq(0)
    end

    it 'returns most specific instance per definition identifier' do
      # Create these two forms manually instead of using the 'hmis json forms seed'.
      # The seed context also creates default system instances,
      # whereas this spec file wants to start from a clean slate of instances.
      create(:hmis_form_definition, role: role, identifier: 'move_in_date', data_source: data_source)
      create(:hmis_form_definition, role: role, identifier: 'date_of_engagement', data_source: data_source)

      mid_ptype = create(:hmis_form_instance, role: role, entity: nil, project_type: 13, definition_identifier: 'move_in_date', data_collected_about: 'HOH', data_source: data_source)
      mid_project = create(:hmis_form_instance, role: role, entity: project, definition_identifier: mid_ptype.definition_identifier, data_collected_about: 'HOH_AND_ADULTS', data_source: data_source)

      doe_default = create(:hmis_form_instance, role: role, entity: nil, definition_identifier: 'date_of_engagement', data_collected_about: 'ALL_CLIENTS', data_source: data_source)
      doe_org = create(:hmis_form_instance, role: role, entity: project.organization, definition_identifier: doe_default.definition_identifier, data_collected_about: 'HOH', data_source: data_source)

      expect(selected_instances).to contain_exactly(
        have_attributes(definition: mid_project.definition, data_collected_about: mid_project.data_collected_about),
        have_attributes(definition: doe_default.definition, data_collected_about: doe_org.data_collected_about),
      )
    end

    it 'does not return draft forms, even for active instances' do
      create(:hmis_form_definition, role: role, identifier: 'abc-assessment', status: :draft, data_source: data_source)
      create(:hmis_form_instance, role: role, entity: project, definition_identifier: 'abc-assessment', data_source: data_source)

      expect(selected_instances).to be_empty
    end
  end

  describe 'staff assignments enabled' do
    let!(:other_project) { create :hmis_hud_project }

    it 'returns true if a config exists for this project' do
      Hmis::ProjectStaffAssignmentConfig.new(project_id: project.id, data_source: data_source).save!
      expect(project.staff_assignments_enabled?).to eq(true)
      expect(other_project.staff_assignments_enabled?).to eq(false)
    end

    it 'returns true if a config exists for this project type' do
      Hmis::ProjectStaffAssignmentConfig.new(project_type: project.project_type, data_source: data_source).save!
      expect(project.staff_assignments_enabled?).to eq(true)
    end

    it 'returns true if a config exist for this project organization' do
      Hmis::ProjectStaffAssignmentConfig.new(organization: project.organization, data_source: data_source).save!
      expect(project.staff_assignments_enabled?).to eq(true)
    end
  end

  describe '.receiving_legacy_referrals' do
    let!(:referral_definition) { create(:hmis_form_definition, data_source: data_source, status: :published, role: :REFERRAL) }
    let!(:member) { create(:hmis_hud_project, data_source: data_source) }
    let!(:non_member) { create(:hmis_hud_project, data_source: data_source) }
    let!(:group) { create(:hmis_project_group, data_source: data_source, with_projects: [member]) }

    before do
      create(:hmis_form_instance, definition: referral_definition, data_source: data_source, entity: group, active: true)
    end

    it 'returns projects in a group targeted by an active referral rule' do
      result = described_class.receiving_legacy_referrals(data_source.id)

      expect(result).to include(member)
      expect(result).not_to include(non_member)
    end

    it 'loads group membership with a query count independent of the number of projects' do
      count_queries = lambda do
        count = 0
        callback = ->(*) { count += 1 }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          described_class.receiving_legacy_referrals(data_source.id).to_a
        end
        count
      end

      count_queries.call # warm schema caches
      few = count_queries.call
      group.projects << Array.new(5) { create(:hmis_hud_project, data_source: data_source) }
      many = count_queries.call

      expect(many).to eq(few)
    end
  end

  describe '.with_ce_enabled' do
    context 'with config matching by project_id' do
      let!(:config) { create(:hmis_project_ce_config, project: project) }

      it 'returns only the matching open project' do
        expect(Hmis::Hud::Project.with_ce_enabled).to contain_exactly(project)
      end
    end

    context 'with config matching by project_type' do
      let!(:project) { create(:hmis_hud_project, data_source: data_source, project_type: 2) }
      let!(:config) { create(:hmis_project_ce_config, project_type: 2, data_source: data_source) }

      it 'returns all open projects with matching project_type' do
        expect(Hmis::Hud::Project.with_ce_enabled).to contain_exactly(project)
      end
    end

    context 'with config matching by organization_id' do
      let!(:organization) { create(:hmis_hud_organization, data_source: data_source) }
      let!(:project) { create(:hmis_hud_project, data_source: data_source, organization: organization) }
      let!(:config) { create(:hmis_project_ce_config, organization: organization) }

      it 'returns all open projects in the matching organization' do
        expect(Hmis::Hud::Project.with_ce_enabled).to contain_exactly(project)
      end
    end

    context 'with multiple configs' do
      let!(:project_1) { create(:hmis_hud_project, data_source: data_source, project_type: 1) }
      let!(:project_2) { create(:hmis_hud_project, data_source: data_source, project_type: 2) }
      let!(:project_3) { create(:hmis_hud_project, data_source: data_source, project_type: 3) }
      let!(:config_1) { create(:hmis_project_ce_config, project: project_1) }
      let!(:config_2) { create(:hmis_project_ce_config, project_type: 2, data_source: data_source) }
      let!(:config_3) { create(:hmis_project_ce_config, organization: project_3.organization) }

      it 'returns all matching open projects' do
        expect(Hmis::Hud::Project.with_ce_enabled).to contain_exactly(project_1, project_2, project_3)
      end
    end

    context 'with soft-deleted config' do
      let!(:config) { create(:hmis_project_ce_config, project: project, deleted_at: 1.day.ago) }

      it 'does not return projects with a soft-deleted config' do
        expect(Hmis::Hud::Project.with_ce_enabled).to be_empty
      end
    end

    context 'with no matching config' do
      it 'returns no projects' do
        expect(Hmis::Hud::Project.with_ce_enabled).to be_empty
      end
    end

    context 'with closed project matching config' do
      let!(:project) { create(:hmis_hud_project, data_source: data_source, project_type: 1) }
      let!(:closed_project) { create(:hmis_hud_project, data_source: data_source, project_type: 1, operating_end_date: 1.year.ago) }
      let!(:config) { create(:hmis_project_ce_config, project_type: 1, data_source: data_source) }

      it 'does not return closed projects' do
        expect(Hmis::Hud::Project.with_ce_enabled).to contain_exactly(project)
        expect(Hmis::Hud::Project.with_ce_enabled).not_to include(closed_project)
      end
    end
  end

  describe '.with_ce_waitlists_enabled' do
    context 'with config that supports waitlist referrals' do
      let!(:config) { create(:hmis_project_ce_config, project: project, supports_waitlist_referrals: true) }

      it 'returns the matching open project' do
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).to contain_exactly(project)
      end
    end

    context 'with config that does not support waitlist referrals' do
      let!(:config) { create(:hmis_project_ce_config, project: project, supports_waitlist_referrals: false, receives_direct_referrals: true) }

      it 'does not return the project' do
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).to be_empty
      end
    end

    context 'with mixed configs' do
      let!(:project_1) { create(:hmis_hud_project, data_source: data_source, project_type: 1) }
      let!(:project_2) { create(:hmis_hud_project, data_source: data_source, project_type: 2) }
      let!(:config_1) { create(:hmis_project_ce_config, project: project_1, supports_waitlist_referrals: true) }
      let!(:config_2) { create(:hmis_project_ce_config, project: project_2, supports_waitlist_referrals: false, receives_direct_referrals: true) }

      it 'returns only projects with waitlist referrals enabled' do
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).to contain_exactly(project_1)
      end
    end

    context 'with config matching by project_type' do
      let!(:project) { create(:hmis_hud_project, data_source: data_source, project_type: 1) }
      let!(:closed_project) { create(:hmis_hud_project, data_source: data_source, project_type: 1, operating_end_date: 1.year.ago) }
      let!(:config) { create(:hmis_project_ce_config, project_type: 1, supports_waitlist_referrals: true, data_source: data_source) }

      it 'returns all open projects with matching project_type' do
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).to contain_exactly(project)
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).not_to include(closed_project)
      end
    end

    context 'with config matching by organization_id' do
      let!(:organization) { create(:hmis_hud_organization, data_source: data_source) }
      let!(:project) { create(:hmis_hud_project, data_source: data_source, organization: organization) }
      let!(:config) { create(:hmis_project_ce_config, organization: organization, supports_waitlist_referrals: true) }

      it 'returns all open projects in the matching organization' do
        expect(Hmis::Hud::Project.with_ce_waitlists_enabled).to contain_exactly(project)
      end
    end
  end
end
