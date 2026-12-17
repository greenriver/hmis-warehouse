###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Data quality report chart project labels', type: :model do
  let(:confidential_name) { GrdaWarehouse::Hud::Project.confidential_project_name }
  let(:numbered_confidential_name) { "#{confidential_name} (2)" }
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:first_project) { create(:hud_project, data_source: data_source, ProjectName: 'Shelter A', ProjectType: 1, confidential: true) }
  let!(:second_project) { create(:hud_project, data_source: data_source, ProjectName: 'Shelter B', ProjectType: 1, confidential: true) }
  let(:project_group) { create(:project_group, projects: [first_project, second_project]) }
  let(:collection) { create(:collection) }
  let(:name_viewer) { create(:acl_user) }
  let(:viewer) { create(:acl_user) }

  before do
    collection.set_viewables({ projects: [first_project.id, second_project.id] })
    setup_access_control(name_viewer, create(:can_view_confidential_projects), collection)
  end

  [:data_quality_report_version_four, :data_quality_report_version_five].each do |factory|
    describe factory.to_s.delete_prefix('data_quality_report_') do
      let!(:report) { create(factory, project_group: project_group) }

      def census(report, count)
        report.report_range.range.to_h { |date| [date.iso8601, count] }
      end

      before do
        [[first_project, 1], [second_project, 2]].each do |project, count|
          Reporting::DataQualityReports::Project.create!(
            report_id: report.id,
            project_id: project.id,
            nightly_client_census: census(report, count),
            nightly_household_census: census(report, count),
            calculated_at: Time.current,
          )
        end
        Reporting::DataQualityReports::ProjectGroup.create!(
          report_id: report.id,
          nightly_client_census: census(report, 3),
          nightly_household_census: census(report, 3),
          calculated_at: Time.current,
        )
      end

      def fresh_report
        report.class.find(report.id)
      end

      [:bed_census_data, :unit_census_data].each do |method|
        it "keeps a separate #{method} series for each confidential project" do
          days = report.report_range.range.count
          series = fresh_report.public_send(method, user: viewer)[:data].except('Total')

          expect(series).to eq(confidential_name => [1] * days, numbered_confidential_name => [2] * days)
        end

        it "labels #{method} series for the user passed on each call" do
          same_report = fresh_report

          aggregate_failures 'checking each user' do
            expect(same_report.public_send(method, user: viewer)[:data].keys).to contain_exactly(confidential_name, numbered_confidential_name, 'Total')
            expect(same_report.public_send(method, user: name_viewer)[:data].keys).to contain_exactly('Shelter A', 'Shelter B', 'Total')
          end
        end
      end

      {
        average_time_to_enter: 'Goal',
        average_time_to_exit: 'Goal',
        enrolled_length_of_stay: 'Totals',
        ph_destinations: 'Goal',
      }.each do |method, extra_series|
        it "keeps a separate #{method} series and drill-down project for each confidential project" do
          chart = fresh_report.public_send(method, viewer)

          aggregate_failures 'checking series and drill-down ids' do
            expect(chart[:data].keys).to contain_exactly(confidential_name, numbered_confidential_name, extra_series)
            expect(chart[:projects]).to eq(confidential_name => first_project.id, numbered_confidential_name => second_project.id)
          end
        end
      end

      it 'gives a project the same label in census and drill-down data' do
        same_report = fresh_report
        census_label = same_report.bed_census_data(user: viewer)[:data].key([2] * report.report_range.range.count)

        expect(same_report.average_time_to_enter(viewer)[:projects][census_label]).to eq(second_project.id)
      end
    end
  end

  describe 'version_three' do
    let(:stored_report) do
      {
        'bed_utilization' => {
          'labels' => ['2016-01-01'],
          'data' => { 'Shelter A' => [1], 'Shelter B' => [2], 'Total' => [3] },
        },
        'average_timeliness_of_entry' => {
          'labels' => ['', 'Days to Entry', ''],
          'data' => { 'Shelter A' => [0, 4, 0], 'Shelter B' => [0, 6, 0], 'Goal' => [5, 5, 5] },
          'projects' => { 'Shelter A' => first_project.id, 'Shelter B' => second_project.id },
        },
        'project_missing' => {
          'Shelter A' => { 'labels' => ['name'], 'data' => { 'Complete' => [90] } },
          'Shelter B' => { 'labels' => ['name'], 'data' => { 'Complete' => [80] } },
        },
      }
    end
    let(:report) { create(:data_quality_report_version_three, project_group: project_group, report: stored_report) }

    it 'replaces confidential project names in chart series and drill-down keys' do
      aggregate_failures 'checking each chart' do
        expect(report.chart_data('bed_utilization', user: viewer)['data']).to eq(
          confidential_name => [1], numbered_confidential_name => [2], 'Total' => [3],
        )
        timeliness = report.chart_data('average_timeliness_of_entry', user: viewer)
        expect(timeliness['data']).to eq(
          confidential_name => [0, 4, 0], numbered_confidential_name => [0, 6, 0], 'Goal' => [5, 5, 5],
        )
        expect(timeliness['projects']).to eq(confidential_name => first_project.id, numbered_confidential_name => second_project.id)
      end
    end

    it 'keeps confidential project names for a user who can see them' do
      expect(report.chart_data('bed_utilization', user: name_viewer)['data'].keys).to eq(['Shelter A', 'Shelter B', 'Total'])
    end

    it 'labels each completeness chart with the name the user may see and its project id' do
      expect(report.completeness_charts(user: viewer)).to eq(
        [
          { label: confidential_name, data: stored_report['project_missing']['Shelter A'], project_id: first_project.id },
          { label: numbered_confidential_name, data: stored_report['project_missing']['Shelter B'], project_id: second_project.id },
        ],
      )
    end
  end
end
