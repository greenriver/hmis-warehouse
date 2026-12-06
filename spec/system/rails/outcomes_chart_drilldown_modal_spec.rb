###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The layout renders the ajax modal and the inactive-session modal. Chart
# drill-downs must open the ajax modal only.
RSpec.feature 'RRH/PSH chart drill-down modal', type: :rails_system do
  include_context 'RailsSystemHelper'

  chart_kinds = ['time', 'makeup', 'returns', 'destination']

  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }
  let(:support_url) { clients_warehouse_reports_psh_index_path(metric: :enrolled_clients) }
  let(:month) { Date.current.end_of_month.to_s }
  let(:months) { ['x', month, month] }

  # Series values for each kind, in the shape the report builds them.
  let(:chart_data) do
    {
      'time' => { labels: months, data: [months, ['All', 1, 2]], support: { month => { 'All' => { count: 3 } } } },
      'makeup' => { labels: months, data: [months, ['All', 10, 20]], support: { month => { 'All' => { numerator: 1, denominator: 10 } } } },
      'returns' => { labels: ['0-7 days'], data: [['Client count', 4]], destinations: [{ 'Somewhere' => 4 }] },
      'destination' => {
        data: [['successful exit to PH', 4]],
        support: { 'successful exit to PH' => { detailed_destinations: { 'Rental by client' => 4 } } },
      },
    }
  end

  def wait_until(&block)
    page.document.synchronize { raise Capybara::ExpectationNotMet, 'condition not met' unless block.call }
  end

  # Appends a chart container and waits for its controller to connect. Returns the element id.
  def insert_chart(kind:, data:, url: support_url, legend_selector: nil, wrapper_class: nil)
    id = "chart-#{SecureRandom.hex(4)}"
    page.execute_script(<<~JS)
      var el = document.createElement('div');
      el.id = #{id.to_json};
      el.style.width = '600px';
      el.setAttribute('data-controller', 'outcomes-chart');
      el.setAttribute('data-outcomes-chart-kind-value', #{kind.to_json});
      el.setAttribute('data-outcomes-chart-support-url-value', #{url.to_json});
      el.setAttribute('data-outcomes-chart-data-value', #{data.to_json.to_json});
      #{"el.setAttribute('data-outcomes-chart-legend-selector-value', #{legend_selector.to_json});" if legend_selector}
      var parent = document.body;
      #{"parent = document.createElement('div'); parent.id = 'wrap-#{id}'; parent.className = #{wrapper_class.to_s.to_json}; document.body.appendChild(parent);" if wrapper_class}
      parent.appendChild(el);
    JS
    wait_until { page.evaluate_script("!!window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'outcomes-chart')") }
    id
  end

  def insert_legend
    id = "legend-#{SecureRandom.hex(4)}"
    page.execute_script("var el = document.createElement('div'); el.id = #{id.to_json}; document.body.appendChild(el);")
    id
  end

  def follow_link(id, point)
    page.execute_script(<<~JS)
      window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'outcomes-chart').followLink(#{point.to_json})
    JS
  end

  def show_tooltip(id)
    page.execute_script(<<~JS)
      window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'outcomes-chart').chart.tooltip.show({ index: 0 })
    JS
  end

  # Width of the chart's column, excluding the column's padding.
  def content_width(chart)
    page.evaluate_script(<<~JS)
      (function() {
        var column = document.querySelector('#{chart}').parentElement;
        var style = getComputedStyle(column);
        return column.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      })()
    JS
  end

  # Records the url without sending the request; the url has no route.
  def record_ajax_urls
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

    before do
      Collection.maintain_system_groups
      collection.set_viewables({ reports: report_definitions.map(&:id) })
      setup_access_control(user, role, collection)
      sign_in_user(user)
      visit warehouse_reports_psh_index_path
    end

    chart_kinds.each do |kind|
      it "opens only the ajax modal for a #{kind} chart click" do
        id = insert_chart(kind: kind, data: chart_data.fetch(kind))
        follow_link(id, { index: 0, id: 'successful exit to PH', name: 'All' })

        expect(page).to have_css('#ajax-modal', text: /supporting data/i)
        expect(page).to have_css('.modal.show', count: 1)
        expect(page).to have_css('#ajax-modal.show')
        expect(page).to have_no_css('#inactive-session-modal .modal.show')
      end
    end

    {
      'time' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'makeup' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'returns' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'destination' => { id: 'A & B', param: 'destination=A%20%26%20B' },
    }.each do |kind, expected|
      it "encodes an ampersand in the #{kind} chart click param" do
        record_ajax_urls
        id = insert_chart(kind: kind, data: chart_data.fetch(kind))
        follow_link(id, { index: 0, id: expected[:id] || 'x', name: expected[:name] || 'x' })

        wait_until { requested_urls.size == 1 }
        expect(requested_urls.first).to start_with(support_url)
        expect(requested_urls.first).to include("&#{expected[:param]}")
      end
    end

    it 'ignores a chart click when the support url is blank' do
      record_ajax_urls
      id = insert_chart(kind: 'destination', data: chart_data.fetch('destination'), url: '')
      follow_link(id, { id: 'successful exit to PH' })

      expect(requested_urls).to eq([])
      expect(page).to have_no_css('.modal.show')
    end

    it 'draws the chart type each kind configures' do
      shapes = { 'time' => '.bb-lines', 'makeup' => '.bb-lines', 'returns' => '.bb-bars', 'destination' => '.bb-arcs' }
      shapes.each do |kind, selector|
        id = insert_chart(kind: kind, data: chart_data.fetch(kind))
        expect(page).to have_css("##{id} svg #{selector}")
      end
    end

    it 'shows No Records Found for a chart with no data' do
      id = insert_chart(kind: 'time', data: {})

      expect(page).to have_css("##{id}", text: 'No Records Found')
    end

    it 'keeps a single No Records Found heading after the chart is detached and re-attached' do
      id = insert_chart(kind: 'time', data: {})
      expect(page).to have_css("##{id} h4", text: 'No Records Found', count: 1)

      page.execute_script("var el = document.getElementById('#{id}'); el.remove(); document.body.appendChild(el);")
      expect(page.evaluate_script("!!window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'outcomes-chart')")).to be(true)
      expect(page).to have_css("##{id} h4", text: 'No Records Found', count: 1)
    end

    ['time', 'makeup'].each do |kind|
      it "renders a series name as text in the #{kind} tooltip" do
        name = '<b>x</b>'
        support = { count: 3, numerator: 1, denominator: 2 }
        data = { labels: months, data: [months, [name, 1, 2]], support: { month => { name => support } } }
        id = insert_chart(kind: kind, data: data)
        show_tooltip(id)

        expect(page).to have_css("##{id} .bb-tooltip-container .name", text: name)
        expect(page).to have_no_css("##{id} .bb-tooltip-container b")
      end

      it "renders a series name as text in the #{kind} legend" do
        name = '<b>x</b>'
        data = { labels: months, data: [months, [name, 1, 2]], support: { month => { name => { count: 3 } } } }
        legend_id = insert_legend
        insert_chart(kind: kind, data: data, legend_selector: "##{legend_id}")

        expect(page).to have_css("##{legend_id}", text: name)
        expect(page).to have_no_css("##{legend_id} b")
      end
    end

    it 'renders the series name and a destination name as text in the returns tooltip' do
      name = '<b>x</b>'
      destination = '<i>y</i>'
      data = { labels: ['0-7 days'], data: [[name, 4]], destinations: [{ destination => 4 }] }
      id = insert_chart(kind: 'returns', data: data)
      show_tooltip(id)

      expect(page).to have_css("##{id} .bb-tooltip-container .name", text: name)
      expect(page).to have_css("##{id} .bb-tooltip-container .text-left", text: "#{destination} (4)")
      expect(page).to have_no_css("##{id} .bb-tooltip-container b")
      expect(page).to have_no_css("##{id} .bb-tooltip-container i")
    end

    it 'renders the group name and a destination name as text in the destination tooltip' do
      group = '<b>g</b>'
      name = '<i>y</i>'
      data = { data: [[group, 4]], support: { group => { detailed_destinations: { name => 4 } } } }
      id = insert_chart(kind: 'destination', data: data)
      page.execute_script(<<~JS)
        window.Stimulus.getControllerForElementAndIdentifier(document.getElementById('#{id}'), 'outcomes-chart').chart.tooltip.show({ data: { id: #{group.to_json}, value: 4, index: 0, ratio: 1 } })
      JS

      expect(page).to have_css("##{id} .bb-tooltip-container .name", text: group)
      expect(page).to have_css("##{id} .bb-tooltip-container li", text: "#{name} (4)")
      expect(page).to have_no_css("##{id} .bb-tooltip-container b")
      expect(page).to have_no_css("##{id} .bb-tooltip-container i")
    end

    it 'opens the drill-down modal when a drawn destination slice is clicked' do
      record_ajax_urls
      destination = 'successful exit to PH'
      id = insert_chart(kind: 'destination', data: { data: [[destination, 4]] })
      find("##{id} .bb-arc", match: :first).click

      wait_until { requested_urls.size == 1 }
      expect(requested_urls.first).to include("&destination=#{ERB::Util.url_encode(destination)}")
    end

    it 'draws a time chart at its column width after its closed panel opens' do
      panel = '#jTimeInPrePlacementChart'
      chart = "#{panel} .jTimeInPrePlacementChart"
      expect(page).to have_css(panel, visible: :hidden)
      page.find("a[href='#{panel}']").click

      expect(page).to have_css("#{panel}.show")
      wait_until { page.evaluate_script("Number(document.querySelector('#{chart} svg')?.getAttribute('width'))") > 0 }
      svg_width = page.evaluate_script("document.querySelector('#{chart} svg').getBoundingClientRect().width")
      expect(svg_width).to be_within(2).of(content_width(chart))
    end

    it 'draws a time chart in a panel open on load at its column width' do
      chart = '#jTimeInStabilizationChart.show .jTimeInStabilizationChart'
      expect(page).to have_css("#{chart} svg")

      # Billboard redraws after a resize on a timer, so retry until the widths match.
      page.document.synchronize do
        svg_width = page.evaluate_script("document.querySelector('#{chart} svg').getBoundingClientRect().width")
        gap = (svg_width - content_width(chart)).abs
        raise Capybara::ExpectationNotMet, "chart svg is #{gap}px off its column content width" if gap > 2
      end
    end

    it 'keeps a drawn chart at its width while its panel is closed' do
      panel = '#jTimeInStabilizationChart'
      chart = "#{panel} .jTimeInStabilizationChart"
      expect(page).to have_css("#{chart} svg")
      page.document.synchronize do
        svg_width = page.evaluate_script("document.querySelector('#{chart} svg').getBoundingClientRect().width")
        raise Capybara::ExpectationNotMet, 'chart not at column width' if (svg_width - content_width(chart)).abs > 2
      end
      width_before = page.evaluate_script("document.querySelector('#{chart} svg').getAttribute('width')")

      page.find("a[href='#{panel}']").click
      expect(page).to have_css(panel, visible: :hidden)
      # Billboard's own resize redraw runs 200ms after the parent changes size.
      sleep 0.5

      expect(page.evaluate_script("document.querySelector('#{chart} svg').getAttribute('width')")).to eq(width_before)
    end

    it 'redraws a drawn chart at its column width after the window is resized' do
      chart = '#jTimeInStabilizationChart.show .jTimeInStabilizationChart'
      svg_width = -> { page.evaluate_script("document.querySelector('#{chart} svg').getBoundingClientRect().width") }
      expect(page).to have_css("#{chart} svg")
      wait_until { (svg_width.call - content_width(chart)).abs <= 2 }
      width_before = svg_width.call
      original_size = page.current_window.size

      begin
        page.driver.resize(1000, 900)
        wait_until { (svg_width.call - content_width(chart)).abs <= 2 && (width_before - svg_width.call) > 50 }
      ensure
        page.current_window.resize_to(*original_size)
      end
    end
  end

  describe 'a user who cannot view the report', js: true do
    before { sign_in_user(user) }

    it 'navigates the whole page instead of rendering the response in the modal' do
      visit edit_account_path

      page.execute_script("window.ajaxModalInstance.loadUrl('#{support_url}')")

      expect(page).to have_current_path(user.my_root_path)
      expect(page).to have_no_css('#ajax-modal.show')
    end
  end
end
