###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Filters::FilterBase, type: :model do
  let!(:data_source) { create :data_source_fixed_id }
  let!(:organization) { create :grda_warehouse_hud_organization }
  let!(:es_project) { create :grda_warehouse_hud_project, ProjectType: 1, OrganizationID: organization.OrganizationID }
  let!(:psh_project) { create :grda_warehouse_hud_project, ProjectType: 3, OrganizationID: organization.OrganizationID }
  let!(:user) { create :acl_user }
  # filter permissions are governed by the projects you can see in the reporting context
  let!(:reporting_role) { create :role, can_view_assigned_reports: true }
  let!(:ds_entity_group) { create :collection }

  before :each do
    ds_entity_group.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, reporting_role, ds_entity_group)
  end

  describe 'FilterBase' do
    it 'time_range spans the whole end day, unlike range' do
      filter = Filters::FilterBase.new(user_id: user.id, start: Date.new(2026, 9, 1), end: Date.new(2026, 9, 19))
      expect(filter.range).to eq(Date.new(2026, 9, 1)..Date.new(2026, 9, 19))
      expect(filter.time_range).to eq(Time.zone.local(2026, 9, 1)..Time.zone.local(2026, 9, 19).end_of_day)
    end

    it 'defaults to nothing if nothing is specified' do
      filter_params = {}
      filter = Filters::FilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include psh_project.id
      expect(filter.effective_project_ids).not_to include es_project.id
    end

    it 'only includes projects if they are included somehow, even if ph is specified' do
      filter_params = {
        project_type_codes: [:ph],
      }
      filter = Filters::FilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include psh_project.id
      expect(filter.effective_project_ids).not_to include es_project.id
    end

    it 'does not include ES if projects are specified, but includes the specified project' do
      filter_params = {
        project_ids: [psh_project.id],
        project_type_codes: [],
      }
      filter = Filters::FilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include es_project.id
      expect(filter.effective_project_ids).to include psh_project.id
    end

    it 'does not include any projects if project type codes is empty' do
      filter_params = {
        project_type_codes: [],
      }
      filter = Filters::FilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include es_project.id
      expect(filter.effective_project_ids).not_to include psh_project.id
    end
  end

  describe 'submitted project ids the user cannot see' do
    let!(:other_data_source) { create :source_data_source }
    let!(:invisible_project) { create :grda_warehouse_hud_project, ProjectType: 1, data_source_id: other_data_source.id }

    it 'drops the invisible project from effective_project_ids' do
      filter = Filters::FilterBase.new(user_id: user.id).update(project_ids: [psh_project.id, invisible_project.id])
      expect(filter.effective_project_ids).to include psh_project.id
      expect(filter.effective_project_ids).not_to include invisible_project.id
    end

    it 'drops the invisible project from secondary_project_ids' do
      filter = Filters::FilterBase.new(user_id: user.id).update(secondary_project_ids: [psh_project.id, invisible_project.id])
      expect(filter.secondary_project_ids).to eq [psh_project.id]
    end

    it 'rechecks secondary_project_ids after they are reassigned' do
      filter = Filters::FilterBase.new(user_id: user.id).update(secondary_project_ids: [invisible_project.id])
      expect(filter.secondary_project_ids).to be_empty

      filter.secondary_project_ids = [psh_project.id]
      expect(filter.secondary_project_ids).to eq [psh_project.id]
    end
  end

  describe 'submitted confidential project ids' do
    let!(:confidential_project) do
      create :grda_warehouse_hud_project, ProjectType: 1, OrganizationID: organization.OrganizationID, confidential: true
    end

    it 'drops a confidential project for a user who cannot report on confidential projects' do
      filter = Filters::FilterBase.new(user_id: user.id).update(project_ids: [psh_project.id, confidential_project.id])
      expect(filter.effective_project_ids).to include psh_project.id
      expect(filter.effective_project_ids).not_to include confidential_project.id
    end

    it 'drops a confidential project for the system user in a report filter' do
      system_user = User.setup_system_user
      filter = Filters::FilterBase.new(user_id: system_user.id).update(project_ids: [psh_project.id, confidential_project.id])
      expect(filter.effective_project_ids).to include psh_project.id
      expect(filter.effective_project_ids).not_to include confidential_project.id
    end
  end

  describe Filters::SystemProjectFilter do
    let!(:other_data_source) { create :source_data_source }
    let!(:project_outside_acls) { create :grda_warehouse_hud_project, ProjectType: 1, data_source_id: other_data_source.id }

    it 'can only be built from a project group' do
      expect { described_class.new }.to raise_error(NoMethodError)
    end

    it 'resolves a project group the user cannot see' do
      hidden_group = create :project_group, projects: [psh_project, project_outside_acls]
      expect(GrdaWarehouse::ProjectGroup.viewable_by(user)).not_to include hidden_group

      filter = described_class.for_project_group(hidden_group)

      expect(filter.effective_project_ids).to contain_exactly(psh_project.id, project_outside_acls.id)
    end
  end

  describe Filters::SystemProjectHudFilter do
    it 'can only be built from a project group' do
      expect { described_class.new }.to raise_error(NoMethodError)
    end
  end

  describe 'a viewable project group containing a project the user cannot see' do
    let!(:other_data_source) { create :source_data_source }
    let!(:invisible_project) { create :grda_warehouse_hud_project, ProjectType: 1, data_source_id: other_data_source.id }
    let!(:project_group) { create :project_group, projects: [psh_project, invisible_project] }

    before do
      ds_entity_group.set_viewables({ data_sources: [data_source.id], project_groups: [project_group.id] })
    end

    it 'limits effective_project_ids to the group projects the user can report on' do
      filter = Filters::FilterBase.new(user_id: user.id).update(project_group_ids: [project_group.id])
      expect(filter.effective_project_ids).to eq [psh_project.id]
    end

    it 'limits secondary project group projects to the ones the user can report on' do
      filter = Filters::FilterBase.new(user_id: user.id).update(secondary_project_group_ids: [project_group.id])
      expect(filter.effective_project_ids_from_secondary_project_groups).to eq [psh_project.id]
    end

    it 'limits HudFilterBase effective_project_ids the same way' do
      filter = Filters::HudFilterBase.new(user_id: user.id).update(project_group_ids: [project_group.id])
      expect(filter.effective_project_ids).to eq [psh_project.id]
    end

    it 'keeps every group project in a SystemProjectFilter, which cohort automation uses' do
      confidential_project = create(
        :grda_warehouse_hud_project,
        ProjectType: 1,
        OrganizationID: organization.OrganizationID,
        confidential: true,
      )
      project_group.projects << confidential_project

      filter = Filters::SystemProjectFilter.for_project_group(project_group)

      expect(filter.effective_project_ids).to contain_exactly(
        psh_project.id,
        invisible_project.id,
        confidential_project.id,
      )
    end
  end

  describe 'a viewable project group containing confidential projects the user can view' do
    let!(:confidential_project) do
      create :grda_warehouse_hud_project, ProjectType: 1, OrganizationID: organization.OrganizationID, confidential: true
    end
    let!(:confidential_organization) { create :grda_warehouse_hud_organization, confidential: true }
    let!(:project_in_confidential_organization) do
      create :grda_warehouse_hud_project, ProjectType: 1, OrganizationID: confidential_organization.OrganizationID
    end
    let!(:project_group) do
      create :project_group, projects: [psh_project, confidential_project, project_in_confidential_organization]
    end

    before do
      ds_entity_group.set_viewables({ data_sources: [data_source.id], project_groups: [project_group.id] })
    end

    def effective_project_ids_for_group
      filter = Filters::FilterBase.new(user_id: user.id).update(project_group_ids: [project_group.id])
      filter.effective_project_ids
    end

    it 'leaves confidential projects out for a user who cannot report on confidential projects' do
      expect(user.can_report_on_confidential_projects?).to be false

      expect(effective_project_ids_for_group).to eq [psh_project.id]
    end

    it 'includes confidential projects for a user who can report on confidential projects' do
      confidential_reporting_role = create :role, can_report_on_confidential_projects: true
      setup_access_control(user, confidential_reporting_role, ds_entity_group)

      expect(effective_project_ids_for_group).to contain_exactly(
        psh_project.id,
        confidential_project.id,
        project_in_confidential_organization.id,
      )
    end
  end

  describe 'project access granted only through a project access group' do
    let!(:confidential_project) do
      create :grda_warehouse_hud_project, ProjectType: 1, OrganizationID: organization.OrganizationID, confidential: true
    end
    let!(:project_group) { create :project_group, projects: [psh_project, confidential_project] }
    let!(:group_access_user) { create :acl_user }
    let!(:projects_collection) { create :collection, collection_type: 'Projects' }

    before do
      projects_collection.set_viewables({ project_access_groups: [project_group.id] })
      setup_access_control(group_access_user, reporting_role, projects_collection)
    end

    def reportable_project_ids(confidential_scope_limiter: :non_confidential)
      GrdaWarehouse::Hud::Project.viewable_by(
        group_access_user,
        confidential_scope_limiter: confidential_scope_limiter,
        permission: :can_view_assigned_reports,
      ).pluck(:id)
    end

    it 'grants access to the group projects, including a confidential one picked into the group' do
      expect(reportable_project_ids(confidential_scope_limiter: :all)).to contain_exactly(
        psh_project.id,
        confidential_project.id,
      )
    end

    it 'does not grant access to projects outside the group' do
      expect(reportable_project_ids(confidential_scope_limiter: :all)).not_to include es_project.id
    end

    it 'leaves the confidential project out of reports for a user who cannot report on confidential projects' do
      expect(reportable_project_ids).to eq [psh_project.id]

      filter = Filters::FilterBase.new(user_id: group_access_user.id).update(
        project_ids: [psh_project.id, confidential_project.id],
      )
      expect(filter.effective_project_ids).to eq [psh_project.id]
    end

    it 'includes the confidential project in reports for a user who can report on confidential projects' do
      confidential_reporting_role = create :role, can_report_on_confidential_projects: true
      setup_access_control(group_access_user, confidential_reporting_role, projects_collection)

      filter = Filters::FilterBase.new(user_id: group_access_user.id).update(
        project_ids: [psh_project.id, confidential_project.id],
      )
      expect(filter.effective_project_ids).to contain_exactly(psh_project.id, confidential_project.id)
    end
  end

  describe 'HudFilterBase' do
    it 'HUD filter does not include any projects if nothing is specified' do
      filter_params = {}
      filter = Filters::HudFilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include psh_project.id
      expect(filter.effective_project_ids).not_to include es_project.id
    end

    it 'includes the PSH if type ph is specified' do
      filter_params = {
        project_type_codes: [:ph],
      }
      filter = Filters::HudFilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).to include psh_project.id
      expect(filter.effective_project_ids).not_to include es_project.id
    end

    it 'does not include ES if projects are specified, but includes the specified project' do
      filter_params = {
        project_ids: [psh_project.id],
        project_type_codes: [],
      }
      filter = Filters::HudFilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include es_project.id
      expect(filter.effective_project_ids).to include psh_project.id
    end

    it 'does not include any projects if project type codes is empty' do
      filter_params = {
        project_type_codes: [],
      }
      filter = Filters::HudFilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids).not_to include es_project.id
      expect(filter.effective_project_ids).not_to include psh_project.id
    end

    it 'includes and excludes projects based on operating start and end dates' do
      psh_project.update(OperatingStartDate: '2020-01-01', OperatingEndDate: '2020-02-01')
      es_project.update(OperatingStartDate: '2020-01-01', OperatingEndDate: '2021-01-05')
      filter_params = {
        project_type_codes: [:ph, :es],
      }
      filter = Filters::HudFilterBase.new(user_id: user.id).update(filter_params)
      expect(filter.effective_project_ids_during_range('2021-01-01'.to_date .. '2021-02-01'.to_date)).not_to include psh_project.id
      expect(filter.effective_project_ids_during_range('2021-01-01'.to_date .. '2021-02-01'.to_date)).to include es_project.id
    end
  end

  [Filters::FilterBase, Filters::HudFilterBase].each do |filter_class|
    describe "#{filter_class} excluded projects" do
      let(:klass) { filter_class }

      def filter_for(params)
        klass.new(user_id: user.id).update(params)
      end

      it 'selects no projects when every selected project is excluded' do
        filter = filter_for(project_ids: [psh_project.id], excluded_project_ids: [psh_project.id])
        expect(filter.effective_project_ids).to eq([0])
      end

      it 'selects no projects when every selected project type is excluded' do
        filter = filter_for(project_ids: [psh_project.id], excluded_project_type_numbers: [psh_project.ProjectType])
        expect(filter.effective_project_ids).to eq([0])
      end

      it 'keeps the selected projects that are not excluded' do
        filter = filter_for(project_ids: [psh_project.id, es_project.id], excluded_project_ids: [es_project.id])
        expect(filter.effective_project_ids).to eq([psh_project.id])
      end

      it 'selects no projects when nothing is selected and 0 is excluded' do
        filter = filter_for(excluded_project_ids: ['0'])
        expect(filter.effective_project_ids).to eq([0])
      end
    end
  end

  describe 'date parsing for :on param' do
    before { freeze_time }
    after { travel_back }
    let(:today) { Date.current }
    let(:base) { Filters::FilterBase.new(user_id: user.id) }
    let(:test_date) { Date.new(2025, 4, 27) }

    it 'accepts Date object' do
      expect { base.update(on: test_date) }.not_to raise_error
      expect(base.on).to eq test_date
    end

    it 'accepts US string format' do
      us_str = test_date.strftime('%b %d, %Y')
      expect { base.update(on: us_str) }.not_to raise_error
      expect(base.on).to eq test_date
    end

    it 'accepts ISO string format' do
      iso_str = test_date.strftime('%Y-%m-%d')
      expect { base.update(on: iso_str) }.not_to raise_error
      expect(base.on).to eq test_date
    end

    it 'raises on garbage string' do
      expect { base.update(on: 'notadate') }.to raise_error(ArgumentError)
    end

    it 'raises on slash date string' do
      slash_str = test_date.strftime('%m/%d/%Y')
      expect { base.update(on: slash_str) }.to raise_error(ArgumentError)
    end

    it 'raises on slash ISO date string' do
      slash_iso_str = test_date.strftime('%Y/%m/%d')
      expect { base.update(on: slash_iso_str) }.to raise_error(ArgumentError)
    end

    it 'raises on alternative US date string' do
      alt_us_str = test_date.strftime('%d %b %Y')
      expect { base.update(on: alt_us_str) }.to raise_error(ArgumentError)
    end

    it 'accepts nil' do
      expect { base.update(on: nil) }.not_to raise_error
      expect(base.on).to eq(today)
    end
  end

  describe 'disabilities filtering' do
    let(:filter) { Filters::FilterBase.new(user_id: user.id) }
    let(:hiv_aids_id) { 8 }
    let(:physical_disability_id) { 5 }
    let!(:hiv_status_viewer_role) { create :role, can_view_hiv_status: true }

    context 'when user has HIV/AIDS viewing permission' do
      before do
        setup_access_control(user, hiv_status_viewer_role, ds_entity_group)
      end

      it 'includes HIV/AIDS in available disabilities' do
        expect(filter.available_disabilities).to include('HIV/AIDS')
      end

      it 'allows setting HIV/AIDS as a disability filter' do
        filter.update(disabilities: [hiv_aids_id])
        expect(filter.disabilities).to include(hiv_aids_id)
      end

      it 'allows setting multiple disabilities including HIV/AIDS' do
        filter.update(disabilities: [hiv_aids_id, physical_disability_id])
        expect(filter.disabilities).to include(hiv_aids_id, physical_disability_id)
      end
    end

    context 'when user does not have HIV/AIDS viewing permission' do
      before do
        allow(user).to receive(:can_view_hiv_status?).and_return(false)
      end

      it 'excludes HIV/AIDS from available disabilities' do
        expect(filter.available_disabilities).not_to include('HIV/AIDS')
      end

      it 'removes HIV/AIDS from disabilities when set' do
        filter.update(disabilities: [hiv_aids_id])
        expect(filter.disabilities).not_to include(hiv_aids_id)
      end

      it 'keeps other disabilities when HIV/AIDS is included' do
        filter.update(disabilities: [hiv_aids_id, physical_disability_id])
        expect(filter.disabilities).to include(physical_disability_id)
        expect(filter.disabilities).not_to include(hiv_aids_id)
      end
    end
  end

  # Regression coverage for a permission mismatch: these *_options_for_select
  # methods scope through all_project_scope (can_view_assigned_reports), but
  # each underlying model's own options_for_select used to default its
  # internal viewable_by call to :can_view_projects, silently ANDing the two
  # scopes together and returning nothing for a user who only has
  # can_view_assigned_reports (the normal case for HUD report filter forms).
  describe 'options for select scoping for an ACL user with only can_view_assigned_reports' do
    let(:filter) { Filters::FilterBase.new(user_id: user.id) }

    it 'includes the granted data source' do
      expect(filter.data_source_options_for_select(user: user).map(&:last)).to include(data_source.id)
    end

    it 'includes the granted organization' do
      expect(filter.organization_options_for_select(user: user).values.flatten(1).map(&:last)).to include(organization.id)
    end

    it 'includes a project under the granted data source' do
      expect(filter.project_options_for_select(user: user).values.flatten(1).map(&:last)).to include(psh_project.id)
    end

    context 'with a funder on a granted project' do
      let!(:funder) { create :hud_funder, data_source_id: data_source.id, ProjectID: psh_project.ProjectID, Funder: 21 }

      it 'includes the funder' do
        expect(filter.funder_options_for_select(user: user).map(&:last)).to include('21')
      end
    end
  end

  # Regression coverage for the same permission mismatch inside
  # available_coc_codes: a submitted coc_code used to be silently stripped
  # (falling back to blank) for an ACL user granted only
  # can_view_assigned_reports, tripping the "CoC codes can't be blank"
  # validation on report submission even though the code was chosen from the
  # (correctly scoped) coc_codes select.
  describe 'coc_codes filtering for an ACL user with only can_view_assigned_reports' do
    let!(:coc_code_lookup) { create :lookup_coc, coc_code: 'XX-500' }
    let!(:project_coc) { create :hud_project_coc, data_source_id: data_source.id, ProjectID: psh_project.ProjectID, CoCCode: 'XX-500' }

    it 'retains a coc_code inherited from a project viewable via can_view_assigned_reports' do
      filter = Filters::HudFilterBase.new(user_id: user.id).update(coc_codes: ['XX-500'])
      expect(filter.coc_codes).to eq(['XX-500'])
      expect(filter).to be_valid
    end

    it 'still strips a coc_code that is not inherited from any viewable project' do
      filter = Filters::HudFilterBase.new(user_id: user.id).update(coc_codes: ['XX-999'])
      expect(filter.coc_codes).to be_empty
      expect(filter).not_to be_valid
    end
  end

  # Regression coverage: report summaries must agree with both the live
  # "N Projects Included" count on the new-report page
  # (Api::HudFiltersController#index) and the report run itself
  # (HudReports::ReportInstance), which both use effective_project_ids. Two
  # independent summary code paths used to display the raw, un-narrowed
  # project_ids instead: selected_params_for_display (xlsx export summaries)
  # and chosen_projects (the HTML report list page's "Projects:" line, via
  # describe_filter_as_html -> describe -> chosen).
  describe 'selected_params_for_display (xlsx export summaries)' do
    let!(:coc_code_lookup) { create :lookup_coc, coc_code: 'XX-500' }
    let!(:psh_project_coc) { create :hud_project_coc, data_source_id: data_source.id, ProjectID: psh_project.ProjectID, CoCCode: 'XX-500' }

    it 'shows only the CoC-narrowed effective projects, not every raw-picked project' do
      filter = Filters::HudFilterBase.new(user_id: user.id).update(
        project_ids: [psh_project.id, es_project.id],
        coc_codes: ['XX-500'],
      )
      displayed = filter.selected_params_for_display['Projects']
      expect(displayed.any? { |name| name.include?(psh_project.ProjectName) }).to eq(true)
      expect(displayed.any? { |name| name.include?(es_project.ProjectName) }).to eq(false)
    end
  end

  describe 'chosen_projects (the HTML report list page "Projects:" line)' do
    let!(:coc_code_lookup) { create :lookup_coc, coc_code: 'XX-500' }
    let!(:psh_project_coc) { create :hud_project_coc, data_source_id: data_source.id, ProjectID: psh_project.ProjectID, CoCCode: 'XX-500' }

    it 'shows only the CoC-narrowed effective projects, not every raw-picked project' do
      filter = Filters::HudFilterBase.new(user_id: user.id).update(
        project_ids: [psh_project.id, es_project.id],
        coc_codes: ['XX-500'],
      )
      expect(filter.chosen_projects).to include(psh_project.ProjectName)
      expect(filter.chosen_projects).not_to include(es_project.ProjectName)
    end
  end

  describe 'defaults regression' do
    it 'evaluates date defaults at instantiation time (dynamic), not class load time (static)' do
      travel_to Date.new(2025, 1, 1)
      filter1 = Filters::FilterBase.new(user_id: user.id)
      expect(filter1.default_on).to eq(Date.new(2025, 1, 1))

      travel_to Date.new(2025, 1, 15)
      filter2 = Filters::FilterBase.new(user_id: user.id)
      expect(filter2.default_on).to eq(Date.new(2025, 1, 15))

      travel_back
    end
  end

  describe 'sub_population' do
    it 'raises when update receives an unregistered sub-population' do
      filter = Filters::FilterBase.new(user_id: user.id, sub_population: :veterans)
      expect { filter.update(sub_population: 'entry') }.to raise_error(AvailableSubPopulations::UnknownSubPopulation)
    end

    it 'keeps a registered sub-population passed as a string' do
      filter = Filters::FilterBase.new(user_id: user.id)
      filter.update(sub_population: 'veterans')
      expect(filter.sub_population).to eq(:veterans)
    end

    it 'raises for an unregistered sub-population passed to new' do
      expect { Filters::DateRangeAndSourcesResidentialOnly.new(user_id: user.id, sub_population: 'all_clients') }.
        to raise_error(AvailableSubPopulations::UnknownSubPopulation)
    end

    it 'falls back to clients for a blank sub-population' do
      filter = Filters::FilterBase.new(user_id: user.id, sub_population: :veterans)
      filter.sub_population = ''
      expect(filter.sub_population).to eq(:clients)
    end

    it 'keeps the outflow-only youth sub-populations on the outflow filter' do
      filter = Filters::OutflowReport.new(user_id: user.id)
      filter.update(sub_population: 'youth_at_search_start')
      expect(filter.sub_population).to eq(:youth_at_search_start)
    end

    it 'labels a filter-specific sub-population from that filter' do
      filter = Filters::OutflowReport.new(user_id: user.id)
      filter.update(sub_population: 'youth_at_search_start')
      expect(filter.chosen_sub_population).to eq('Youth at Search Start')
    end

    it 'labels a registered sub-population' do
      filter = Filters::FilterBase.new(user_id: user.id, sub_population: :veterans)
      expect(filter.chosen_sub_population).to eq('Veterans')
    end

    it 'rejects the outflow-only youth sub-populations on the base filter' do
      expect { Filters::FilterBase.new(user_id: user.id, sub_population: :youth_at_search_start) }.
        to raise_error(AvailableSubPopulations::UnknownSubPopulation)
    end
  end
end
