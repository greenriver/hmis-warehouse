###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The layout renders the ajax modal and the inactive-session modal. Data quality
# chart drill-downs must open the ajax modal only.
RSpec.feature 'Data quality chart drill-down modal', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }
  # The handlers append their keys to the support url; the trailing "x=" absorbs them.
  let(:support_url) { "#{clients_warehouse_reports_psh_index_path(metric: :enrolled_clients)}&x=" }

  # Each kind reads different fields of its data and the click point.
  let(:handler_calls) do
    {
      'income' => {
        data: { labels: ['Earned'] },
        point: { x: 0, name: 'Earned' },
      },
      'no_income' => {
        data: no_income_data(['No Income']),
        point: { index: 0 },
      },
      'ph_destination' => {
        data: { projects: { 'Project A' => 1 } },
        point: { name: 'Project A' },
      },
      'completeness' => {
        data: { columns: ['name'] },
        project_id: 1,
        point: { x: 0, id: 'Missing / Null' },
      },
      'time_to_enter' => {
        data: { projects: { 'Project A' => 1 } },
        point: { name: 'Project A' },
      },
      'time_to_exit' => {
        data: { projects: { 'Project A' => 1 } },
        point: { name: 'Project A' },
      },
      'time_in_program' => {
        data: { projects: { 'Project A' => 1 }, labels: ['0-7'], ranges: { '0-7' => 'r1' } },
        point: { index: 0, name: 'Project A' },
      },
    }
  end

  # Kinds that append free text to the url, with the text set to "A & B".
  # The income kinds lowercase the text and replace spaces with underscores first.
  let(:encoding_support_url) { '/data_quality_reports/support?individual=true' }
  let(:encoding_calls) do
    {
      'income' => {
        call: { data: { labels: ['Earned'] }, point: { x: 0, name: 'A & B' } },
        param: 'metric=a_%26_b',
      },
      'no_income' => {
        call: { data: no_income_data(['A & B']), point: { index: 0 } },
        param: 'metric=a_%26_b',
      },
      'ph_destination' => {
        call: { data: { projects: { 'Project A' => 'A & B' } }, point: { name: 'Project A' } },
        param: 'selected_project_id=A%20%26%20B',
      },
      'completeness' => {
        call: { data: { columns: ['A & B'] }, project_id: 1, point: { x: 0, id: 'Missing / Null' } },
        param: 'column=A%20%26%20B',
      },
      'time_to_enter' => {
        call: { data: { projects: { 'Project A' => 'A & B' } }, point: { name: 'Project A' } },
        param: 'selected_project_id=A%20%26%20B',
      },
      'time_to_exit' => {
        call: { data: { projects: { 'Project A' => 'A & B' } }, point: { name: 'Project A' } },
        param: 'selected_project_id=A%20%26%20B',
      },
      'time_in_program' => {
        call: {
          data: { projects: { 'Project A' => 1 }, labels: ['0-7'], ranges: { '0-7' => 'A & B' } },
          point: { index: 0, name: 'Project A' },
        },
        param: 'metric=A%20%26%20B',
      },
    }
  end

  def no_income_data(labels)
    { labels: labels, counts: [3], data: { 'This Project' => [10] } }
  end

  # The report pages load this entry through @per_page_js. The injected elements load it here.
  def load_chart_entry
    page.execute_script(<<~JS)
      var script = document.createElement('script');
      script.src = #{ActionController::Base.helpers.asset_path('data_quality_report.js').to_json};
      document.head.appendChild(script);
    JS
    wait_until { page.evaluate_script("window.Stimulus.router.modulesByIdentifier.has('data-quality-chart')") }
  end

  def wait_until(&block)
    page.document.synchronize { raise Capybara::ExpectationNotMet, 'condition not met' unless block.call }
  end

  # Appends a chart container and waits for its controller to connect. `data` nil leaves the
  # data attribute out. Returns the element id.
  def insert_chart(kind:, data:, url: support_url, project_id: nil, wrapper_class: nil, outer_class: nil)
    id = "chart-#{SecureRandom.hex(4)}"
    page.execute_script(<<~JS)
      var el = document.createElement('div');
      el.id = #{id.to_json};
      el.className = 'jChart';
      el.style.width = '600px';
      el.setAttribute('data-controller', 'data-quality-chart');
      el.setAttribute('data-data-quality-chart-kind-value', #{kind.to_json});
      el.setAttribute('data-data-quality-chart-support-url-value', #{url.to_json});
      #{"el.setAttribute('data-data-quality-chart-data-value', #{data.to_json.to_json});" unless data.nil?}
      #{"el.setAttribute('data-data-quality-chart-project-id-value', #{project_id.to_json});" unless project_id.nil?}
      el.innerHTML = '<p class="jLoading">Loading</p>';
      var parent = document.body;
      #{"parent = document.createElement('div'); parent.id = 'outer-#{id}'; parent.className = #{outer_class.to_s.to_json}; document.body.appendChild(parent);" if outer_class}
      #{"var wrapper = document.createElement('div'); wrapper.id = 'wrap-#{id}'; wrapper.className = #{wrapper_class.to_s.to_json}; parent.appendChild(wrapper); parent = wrapper;" if wrapper_class}
      parent.appendChild(el);
    JS
    wait_until { page.evaluate_script("!!window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'data-quality-chart')") }
    id
  end

  def open_panel(panel_id)
    page.execute_script("var w = document.getElementById('#{panel_id}'); w.classList.add('show'); w.dispatchEvent(new CustomEvent('shown.bs.collapse', { bubbles: true }))")
  end

  def svg_count(id)
    page.evaluate_script("document.querySelectorAll('##{id} svg').length")
  end

  def follow_link(id, point)
    page.execute_script(<<~JS)
      window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'data-quality-chart').followLink(#{point.to_json})
    JS
  end

  def legend_item_names(id)
    page.evaluate_script("Array.from(document.querySelectorAll('##{id} .bb-legend-item')).map((item) => item.textContent)")
  end

  def overlapping_legend_items(id)
    page.evaluate_script(<<~JS)
      (function() {
        var items = Array.from(document.querySelectorAll('##{id} .bb-legend-item text'));
        var rects = items.map((item) => item.getBoundingClientRect());
        var pairs = [];
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            var a = rects[i], b = rects[j];
            if (a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom) {
              pairs.push([items[i].textContent, items[j].textContent]);
            }
          }
        }
        return pairs;
      })()
    JS
  end

  def record_ajax_urls
    # Records the url without sending the request; the url has no route.
    page.execute_script(<<~JS)
      window.requestedUrls = [];
      $.ajax = function(options) {
        window.requestedUrls.push(options.url);
        return { abort: function() {} };
      };
    JS
  end

  def requested_urls
    page.evaluate_script('window.requestedUrls')
  end

  describe 'a user who can view the report', js: true do
    let!(:report_definitions) do
      ['rrh', 'psh', 'shelter', 'th'].map do |name|
        create(:touch_point_report, url: "warehouse_reports/#{name}", name: name)
      end
    end

    let(:closed_panel_data) { { columns: ['name'], labels: ['Name'], data: { 'Complete' => [100], 'Missing / Null' => [0] } } }

    before do
      Collection.maintain_system_groups
      collection.set_viewables({ reports: report_definitions.map(&:id) })
      setup_access_control(user, role, collection)
      sign_in_user(user)
      visit warehouse_reports_psh_index_path
      load_chart_entry
    end

    handler_kinds = ['income', 'no_income', 'ph_destination', 'completeness', 'time_to_enter', 'time_to_exit', 'time_in_program']

    handler_kinds.each do |kind|
      it "opens only the ajax modal for a #{kind} chart click" do
        call = handler_calls.fetch(kind)
        id = insert_chart(kind: kind, data: call[:data], project_id: call[:project_id])
        follow_link(id, call[:point])

        expect(page).to have_css('#ajax-modal', text: /supporting data/i)
        expect(page).to have_css('.modal.show', count: 1)
        expect(page).to have_css('#ajax-modal.show')
        expect(page).to have_no_css('#inactive-session-modal .modal.show')
      end
    end

    handler_kinds.each do |kind|
      it "encodes an ampersand in the #{kind} chart click param" do
        expected = encoding_calls.fetch(kind)
        call = expected[:call]
        record_ajax_urls
        id = insert_chart(kind: kind, data: call[:data], project_id: call[:project_id], url: encoding_support_url)
        follow_link(id, call[:point])

        wait_until { requested_urls.size == 1 }
        expect(requested_urls.first).to start_with(encoding_support_url)
        expect(requested_urls.first).to include("&#{expected[:param]}")
      end
    end

    it 'keeps selected_project_id=undefined for a project-group completeness drill-down' do
      record_ajax_urls
      id = insert_chart(kind: 'completeness', data: { columns: ['name'] }, url: encoding_support_url)
      follow_link(id, { x: 0, id: 'Missing / Null' })

      wait_until { requested_urls.size == 1 }
      expect(requested_urls.first).to include('&selected_project_id=undefined&')
    end

    it 'requests nothing for a completeness click on an unknown series' do
      record_ajax_urls
      id = insert_chart(kind: 'completeness', data: { columns: ['name'] }, project_id: 1, url: encoding_support_url)
      follow_link(id, { x: 0, id: 'Target' })

      expect(requested_urls).to eq([])
      expect(page).to have_no_css('.modal.show')
    end

    it 'requests nothing for a chart click when the support url is blank' do
      record_ajax_urls
      call = handler_calls.fetch('ph_destination')
      id = insert_chart(kind: 'ph_destination', data: call[:data], url: '')
      follow_link(id, call[:point])

      expect(requested_urls).to eq([])
      expect(page).to have_no_css('.modal.show')
    end

    it 'shows No Records Found for a chart with no data' do
      id = insert_chart(kind: 'income', data: {})

      expect(page).to have_css("##{id}", text: 'No Records Found')
      expect(page).to have_no_css("##{id} .jLoading")
    end

    it 'keeps a single No Records Found heading after the chart is detached and re-attached' do
      id = insert_chart(kind: 'income', data: {})
      expect(page).to have_css("##{id} h4", text: 'No Records Found', count: 1)

      page.execute_script("var el = document.getElementById('#{id}'); el.remove(); document.body.appendChild(el);")
      expect(page.evaluate_script("!!window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'data-quality-chart')")).to be(true)
      expect(page).to have_css("##{id} h4", text: 'No Records Found', count: 1)
    end

    it 'shows No Records Found when the chart data is null' do
      page.execute_script(<<~JS)
        var el = document.createElement('div');
        el.id = 'null-chart';
        el.setAttribute('data-controller', 'data-quality-chart');
        el.setAttribute('data-data-quality-chart-kind-value', 'income');
        el.setAttribute('data-data-quality-chart-data-value', 'null');
        el.innerHTML = '<p class="jLoading">Loading</p>';
        document.body.appendChild(el);
      JS

      expect(page).to have_css('#null-chart', text: 'No Records Found')
      expect(page).to have_no_css('#null-chart .jLoading')
    end

    # The minimal data each kind needs to draw, and the element its chart type produces.
    chart_shapes = {
      'bed_census' => ['.bb-lines', { labels: ['A', 'B'], data: { 'Census' => [1, 2] } }],
      'unit_census' => ['.bb-lines', { labels: ['A', 'B'], data: { 'Census' => [1, 2] } }],
      'completeness' => ['.bb-bars', { columns: ['name'], labels: ['Name'], data: { 'Complete' => [100], 'Missing / Null' => [0] } }],
      'income' => ['.bb-bars', { labels: ['A'], data: { 'This Project' => [50], 'Goal' => [80] } }],
      'no_income' => ['.bb-bars', { labels: ['A'], counts: [3], data: { 'This Project' => [10] } }],
      'ph_destination' => ['.bb-bars', { labels: ['A'], projects: { 'Project A' => 1 }, data: { 'Project A' => [50] } }],
      'time_to_enter' => ['.bb-bars', { labels: ['A'], projects: { 'Project A' => 1 }, data: { 'Project A' => [5] } }],
      'time_to_exit' => ['.bb-bars', { labels: ['A'], projects: { 'Project A' => 1 }, data: { 'Project A' => [5] } }],
      'time_in_program' => ['.bb-bars', { labels: ['0-7'], projects: { 'Project A' => 1 }, ranges: { '0-7' => 'r1' }, data: { 'Project A' => [5] } }],
    }

    chart_shapes.each do |kind, (selector, data)|
      it "draws a #{selector} chart for the #{kind} kind" do
        id = insert_chart(kind: kind, data: data)

        expect(page).to have_css("##{id} svg #{selector}")
        expect(page).to have_no_css("##{id} .jLoading")
      end
    end

    it 'opens the drill-down modal when a drawn bar is clicked' do
      record_ajax_urls
      data = { labels: ['A'], projects: { 'Project A' => 1 }, data: { 'Project A' => [100] } }
      id = insert_chart(kind: 'ph_destination', data: data)
      expect(page).to have_css("##{id} .bb-event-rect")
      find("##{id} .bb-event-rect").click

      expect(page).to have_css('#ajax-modal.show')
      wait_until { requested_urls.size == 1 }
      expect(requested_urls.first).to include('&selected_project_id=1')
    end

    {
      'ph_destination' => { labels: ['A'], projects: { '<b>x</b>' => 1 }, data: { '<b>x</b>' => [50] } },
      'time_to_enter' => { labels: ['A'], projects: { '<b>x</b>' => 1 }, data: { '<b>x</b>' => [5] } },
      'time_to_exit' => { labels: ['A'], projects: { '<b>x</b>' => 1 }, data: { '<b>x</b>' => [5] } },
      'time_in_program' => { labels: ['0-7'], projects: { '<b>x</b>' => 1 }, ranges: { '0-7' => 'r1' }, data: { '<b>x</b>' => [5] } },
      'bed_census' => { labels: ['2024-01-01'], data: { '<b>x</b>' => [5] } },
      'unit_census' => { labels: ['2024-01-01'], data: { '<b>x</b>' => [5] } },
    }.each do |kind, data|
      it "renders a project series name as text in the #{kind} tooltip" do
        id = insert_chart(kind: kind, data: data)
        expect(page).to have_css("##{id} svg")
        page.execute_script(<<~JS)
          window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'data-quality-chart').chart.tooltip.show({ index: 0 })
        JS

        expect(page).to have_css("##{id} .bb-tooltip-container .name", text: '<b>x</b>')
        expect(page).to have_no_css("##{id} .bb-tooltip-container b")
      end
    end

    it 'draws a completeness chart at full width with separate legend items when its panel opens' do
      data = { columns: ['name'], labels: ['Name'], data: { 'Complete' => [100], 'Missing / Null' => [0] } }
      id = insert_chart(kind: 'completeness', data: data, wrapper_class: 'collapse')
      page.execute_script("var w = document.getElementById('wrap-#{id}'); w.classList.add('show'); w.dispatchEvent(new CustomEvent('shown.bs.collapse', { bubbles: true }))")

      wait_until { page.evaluate_script("Number(document.querySelector('##{id} svg')?.getAttribute('width'))") > 0 }
      svg_width = page.evaluate_script("document.querySelector('##{id} svg').getBoundingClientRect().width")
      expect(svg_width).to be_within(2).of(page.evaluate_script("document.getElementById('#{id}').clientWidth"))
      expect(legend_item_names(id)).to include('Complete', 'Missing / Null')
      expect(overlapping_legend_items(id)).to be_empty
    end

    it 'redraws a drawn chart at its new width when its container is resized' do
      data = { labels: ['A'], data: { 'This Project' => [50], 'Goal' => [80] } }
      id = insert_chart(kind: 'income', data: data)
      svg_width = -> { page.evaluate_script("document.querySelector('##{id} svg').getBoundingClientRect().width") }
      wait_until { page.evaluate_script("Number(document.querySelector('##{id} svg')?.getAttribute('width'))") > 0 }
      expect(svg_width.call).to be_within(2).of(600)

      page.execute_script("var el = document.getElementById('#{id}'); el.style.width = '300px'")
      wait_until { (svg_width.call - 300).abs <= 2 }
    end

    it 'waits for every closed panel before drawing' do
      id = insert_chart(kind: 'completeness', data: closed_panel_data, wrapper_class: 'collapse', outer_class: 'collapse')
      open_panel("wrap-#{id}")
      expect(svg_count(id)).to eq(0)

      open_panel("outer-#{id}")
      expect(page).to have_css("##{id} svg", count: 1)
      expect(page.evaluate_script("document.querySelector('##{id} svg').getBoundingClientRect().width")).to be > 0
    end

    it 'ignores shown events from inner panels' do
      id = insert_chart(kind: 'completeness', data: closed_panel_data, wrapper_class: 'collapse')
      page.execute_script(<<~JS)
        var sibling = document.createElement('div');
        sibling.id = 'inner-#{id}';
        sibling.className = 'collapse';
        document.getElementById('wrap-#{id}').appendChild(sibling);
      JS
      # Bootstrap adds .show before it fires shown.bs.collapse.
      page.execute_script("document.getElementById('wrap-#{id}').classList.add('show')")
      page.execute_script("document.getElementById('inner-#{id}').dispatchEvent(new CustomEvent('shown.bs.collapse', { bubbles: true }))")
      expect(svg_count(id)).to eq(0)

      open_panel("wrap-#{id}")
      expect(page).to have_css("##{id} svg", count: 1)
    end

    it 'does not draw after removal while waiting on an outer panel' do
      id = insert_chart(kind: 'completeness', data: closed_panel_data, wrapper_class: 'collapse', outer_class: 'collapse')
      open_panel("wrap-#{id}")
      page.execute_script("window.__removed = document.getElementById('#{id}'); window.__removed.remove()")
      wait_until { page.evaluate_script("window.Stimulus.getControllerForElementAndIdentifier(window.__removed, 'data-quality-chart') === null") }

      open_panel("outer-#{id}")
      expect(page.evaluate_script("window.__removed.querySelector('svg')")).to be_nil
    end

    it 'does not draw after removal while waiting on its only panel' do
      id = insert_chart(kind: 'completeness', data: closed_panel_data, wrapper_class: 'collapse')
      page.execute_script("window.__removed = document.getElementById('#{id}'); window.__removed.remove()")
      wait_until { page.evaluate_script("window.Stimulus.getControllerForElementAndIdentifier(window.__removed, 'data-quality-chart') === null") }

      open_panel("wrap-#{id}")
      expect(page.evaluate_script("window.__removed.querySelector('svg')")).to be_nil
    end
  end

  describe 'report pages', js: true do
    let!(:report_definition) do
      GrdaWarehouse::WarehouseReports::ReportDefinition.create!(
        url: 'warehouse_reports/project/data_quality',
        name: 'Project Data Quality',
        report_group: 'Reports',
        description: 'Project Data Quality',
      )
    end
    let!(:page_role) { create(:role, can_view_assigned_reports: true, can_view_projects: true) }
    let!(:data_source) { create(:grda_warehouse_data_source) }
    let!(:organization) { create(:hud_organization, data_source: data_source) }
    let!(:project) { create(:hud_project, data_source: data_source, OrganizationID: organization.OrganizationID) }
    let!(:project_group) { create(:dq_project_group) }
    let(:chart) { '[data-controller="data-quality-chart"]' }
    let(:completeness_chart) { '[data-data-quality-chart-kind-value="completeness"]' }

    def report_attributes
      { completed_at: Time.current, requestor_id: user.id }
    end

    before do
      Collection.maintain_system_groups
      collection.set_viewables({ reports: [report_definition.id], projects: [project.id], project_groups: [project_group.id] })
      setup_access_control(user, page_role, collection)
      sign_in_user(user)
    end

    # Version three stores its chart data in the report column, keyed by project name.
    context 'with a version three report' do
      let(:project_name) { %(a\\'b"<i>c</i>) }
      let!(:report) do
        project.update!(ProjectName: project_name)
        create(
          :data_quality_report_version_three,
          project: project,
          requestor_id: user.id,
          report: v3_report_data,
        )
      end
      let(:v3_report_data) do
        {
          'bed_utilization_totals' => { 'counts' => { 'capacity' => 1, 'average_daily' => 1, 'average_daily_percentage' => 100 } },
          'unit_utilization_totals' => { 'counts' => { 'capacity' => 1, 'average_daily' => 1, 'average_daily_percentage' => 100 } },
          'length_of_stay_totals' => { 'average' => 1, 'buckets' => { '0 days' => 1 } },
          'households' => { 'total_active_households' => 1 },
          'total_clients' => 1,
          'total_active_clients' => 1,
          'average_timeliness_of_entry' => { 'data' => {} },
          'average_timeliness_of_exit' => { 'data' => {} },
          'completeness_percentage' => 100,
          'incorrect_dob' => {},
          'missing_nights' => {},
          'service_after_close' => {},
          'enrollments_with_no_service' => {},
          'individuals_at_family_projects' => {},
          'families_at_individual_projects' => {},
        }.merge(v3_percentages, v3_chart_data)
      end
      let(:v3_percentages) do
        fields = ['name', 'ssn', 'dob', 'veteran', 'ethnicity', 'race']
        long_fields = ['disabling_condition', 'prior_living_situation', 'destination', 'income_at_entry', 'income_at_exit']
        keys = ['missing', 'refused'].flat_map do |kind|
          fields.map { |field| "#{kind}_#{field}_percent" } + long_fields.map { |field| "#{kind}_#{field}_percentage" }
        end
        keys.index_with { 0 }
      end
      let(:v3_chart_data) do
        completeness = {
          'labels' => ['Name'],
          'columns' => ['name'],
          'data' => { 'Complete' => [100], 'Missing / Null' => [0] },
        }
        # Project names label the charts only when there are several.
        { 'project_missing' => { project_name => completeness, 'Other Project' => completeness } }
      end

      it 'connects a chart controller on a version 3 report page' do
        visit project_data_quality_report_path(project.id, report.id)

        expect(page).to have_css("#{completeness_chart} svg", count: 2)
      end

      it 'renders a project name containing markup as text' do
        visit project_data_quality_report_path(project.id, report.id)

        expect(page).to have_css("#{completeness_chart} svg", count: 2)
        expect(page).to have_css('h4', text: project_name)
        expect(page).to have_no_css('h4 i')
      end
    end

    [:four, :five].each do |version|
      context "with a version #{version} report" do
        let(:factory) { "data_quality_report_version_#{version}".to_sym }

        it "connects a chart controller on a version #{version} project report page" do
          report = create(factory, project: project, **report_attributes)
          visit project_data_quality_report_path(project.id, report.id)

          expect(page).to have_css(chart)
          expect(page).to have_no_css("#{chart} .jLoading")
        end

        it "connects a chart controller on a version #{version} project group report page" do
          report = create(factory, project_group: project_group, **report_attributes)
          visit project_group_data_quality_report_path(project_group.id, report.id)

          expect(page).to have_css(chart)
          expect(page).to have_no_css("#{chart} .jLoading")
        end
      end
    end

    context 'with a project whose name contains markup' do
      [:four, :five].each do |version|
        it "renders the name in the version #{version} header as text" do
          project.update!(ProjectName: '<span id="pwn" data-controller="x">p</span>')
          report = create("data_quality_report_version_#{version}".to_sym, project: project, **report_attributes)
          visit project_data_quality_report_path(project.id, report.id)

          expect(page).to have_text('<span id="pwn" data-controller="x">p</span>')
          expect(page).to have_no_css('#pwn')
        end
      end
    end

    context 'with a version four report that has bed census data' do
      it 'draws the bed census line chart on the project report page' do
        report = create(:data_quality_report_version_four, project: project, **report_attributes)
        # Bed utilization is hidden unless a report project has a project type that holds inventory.
        Reporting::DataQualityReports::Project.create!(
          report_id: report.id,
          project_id: project.id,
          project_type: 1,
          calculated_at: Time.current,
          nightly_client_census: {},
          nightly_household_census: {},
        )
        Reporting::DataQualityReports::ProjectGroup.create!(
          report_id: report.id,
          calculated_at: Time.current,
          nightly_client_census: {},
          nightly_household_census: {},
        )
        visit project_data_quality_report_path(project.id, report.id)

        expect(page).to have_css('.bed-census-chart svg .bb-lines')
        expect(page).to have_no_css('.bed-census-chart .jLoading')
      end
    end
  end
end
