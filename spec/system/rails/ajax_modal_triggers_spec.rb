###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The attribute contract that about 80 views use to open, submit to and close
# the shared #ajax-modal, and the redirect response the modal can render.
RSpec.feature 'AjaxModal triggers', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:role) { create(:admin_role, can_edit_collections: true) }
  let!(:collection) { create(:collection) }
  let!(:user) { create(:acl_user) }
  let(:url) { entities_admin_collection_path(collection, entities: :cohorts) }
  let(:content_selector) { '#ajax-modal [data-ajax-modal-content]' }
  let(:modal_text) { 'No data available in table' }

  before do
    setup_access_control(user, role, collection)
    sign_in_user(user)
    visit admin_collection_path(collection)
  end

  # Appends a redirect response element, as the server renders it, to the container.
  def render_redirect_response(target, container: content_selector)
    page.execute_script(<<~JS)
      var holder = $('#{container}');
      var el = document.createElement('div');
      el.id = 'redirect-probe';
      el.setAttribute('data-controller', 'ajax-modal-redirect');
      el.setAttribute('data-ajax-modal-redirect-url-value', #{target.to_json});
      holder.append(el);
    JS
  end

  # Waits until Stimulus has connected a controller, so synchronous effects of connect() have happened.
  def wait_for_controller(selector, identifier)
    page.document.synchronize do
      connected = page.evaluate_script(<<~JS)
        !!window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('#{selector}'), '#{identifier}')
      JS
      raise Capybara::ElementNotFound, "#{identifier} not connected on #{selector}" unless connected
    end
  end

  def expect_redirect_refused(target)
    original_url = page.current_url
    page.execute_script(<<~JS)
      window.warnCalls = [];
      var warn = console.warn;
      console.warn = function() {
        window.warnCalls.push(Array.from(arguments));
        return warn.apply(console, arguments);
      };
    JS

    render_redirect_response(target)

    expect(page).to have_no_css('#ajax-modal.show')
    expect(page.current_url).to eq(original_url)
    expect(page.evaluate_script('window.warnCalls')).to eq([['Refused modal redirect', target]])
  end

  # Bootstrap ignores hide() while the fade-in transition is running.
  def open_modal_and_wait_until_shown
    page.execute_script(<<~JS)
      $('#ajax-modal').one('shown.bs.modal', function() { this.setAttribute('data-shown', 'true'); });
      window.ajaxModalInstance.loadUrl('#{url}');
    JS
    expect(page).to have_css('#ajax-modal[data-shown]')
    expect(page).to have_css(content_selector, text: modal_text)
  end

  # Adds a second modal frame under the container and waits for its controller to connect.
  def insert_modal_frame(container:, id:)
    page.execute_script(<<~JS)
      $('##{id}').remove();
      var frame = document.createElement('div');
      frame.id = '#{id}';
      frame.className = 'modal';
      frame.setAttribute('data-ajax-modal', '');
      frame.setAttribute('data-controller', 'ajax-modal');
      frame.innerHTML = '<div data-ajax-modal-content=""></div>';
      $('#{container}').append(frame);
    JS
    wait_for_controller("##{id}", 'ajax-modal')
  end

  def add_link_and_form_triggers
    page.execute_script(<<~JS)
      $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}">open</a>');
      $('body').append('<form id="trigger-form" data-submits-to-ajax-modal action="#{url}" method="get"></form>');
    JS
  end

  # Returns the options of each $.ajax call made while the block runs.
  def ajax_requests_during
    page.execute_script(<<~JS)
      window.__ajaxRequests = [];
      window.__originalAjax = $.ajax;
      $.ajax = function(options) {
        window.__ajaxRequests.push({ type: options.type || 'GET', data: options.data || null, headers: options.headers || {} });
        return window.__originalAjax.apply($, arguments);
      };
    JS
    yield
    expect(page).to have_css(content_selector, text: modal_text)
    requests = page.evaluate_script('window.__ajaxRequests')
    page.execute_script('$.ajax = window.__originalAjax')
    requests
  end

  def count_ajax_calls_during(&block)
    ajax_requests_during(&block).size
  end

  describe 'triggers', js: true do
    it 'loads a data-loads-in-ajax-modal link into the modal' do
      page.execute_script(<<~JS)
        $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}">open</a>');
      JS

      find('#trigger-link').click

      expect(page).to have_css('#ajax-modal.show')
      expect(page).to have_css(content_selector, text: modal_text)
    end

    it 'loads the link url when an icon inside the link is clicked' do
      page.execute_script(<<~JS)
        $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}"><i id="trigger-icon" style="display:inline-block;width:20px;height:20px">x</i></a>');
      JS

      find('#trigger-icon').click

      expect(page).to have_css(content_selector, text: modal_text)
    end

    it 'submits a data-submits-to-ajax-modal form and renders the response into the modal' do
      page.execute_script(<<~JS)
        $('body').append('<form id="trigger-form" data-submits-to-ajax-modal action="#{url}" method="get"><input type="submit" value="go"></form>');
      JS

      find('#trigger-form input[type=submit]').click

      expect(page).to have_css('#ajax-modal.show')
      expect(page).to have_css(content_selector, text: modal_text)
    end

    it 'closes the modal from a data-ajax-modal-close button' do
      open_modal_and_wait_until_shown

      find("#{content_selector} [data-ajax-modal-close]").click

      expect(page).to have_no_css('#ajax-modal.show')
    end

    it 'sends one request per click after the modal frame reconnects' do
      page.execute_script(<<~JS)
        var frame = document.getElementById('ajax-modal');
        var parent = frame.parentNode;
        parent.removeChild(frame);
        parent.appendChild(frame);
        $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}">open</a>');
      JS

      calls = count_ajax_calls_during { find('#trigger-link').click }

      expect(calls).to eq(1)
    end

    it 'sends the X-AJAX-MODAL header when loading a link' do
      page.execute_script(<<~JS)
        $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}">open</a>');
      JS

      requests = ajax_requests_during { find('#trigger-link').click }

      expect(requests.map { |request| [request['type'], request['headers']['X-AJAX-MODAL']] }).to eq([['GET', true]])
    end

    it 'sends the form method, serialized fields and X-AJAX-MODAL header when submitting a form' do
      page.execute_script(<<~JS)
        $('body').append('<form id="trigger-form" data-submits-to-ajax-modal action="#{url}" method="get">' +
          '<input name="q" value="abc"><input type="checkbox" name="on" value="1" checked>' +
          '<input type="checkbox" name="off" value="1"><input type="submit" value="go"></form>');
      JS

      requests = ajax_requests_during { find('#trigger-form input[type=submit]').click }

      expect(requests.map { |request| [request['type'], request['data'], request['headers']['X-AJAX-MODAL']] }).
        to eq([['get', 'q=abc&on=1', true]])
    end

    # Isolates the nested-frame guard: with no published instance, the other-instance guard cannot apply.
    it 'ignores a modal frame nested in the modal content' do
      open_modal_and_wait_until_shown
      add_link_and_form_triggers
      page.execute_script('window.ajaxModalInstance = undefined')

      insert_modal_frame(container: content_selector, id: 'nested-modal-frame')
      link_calls = count_ajax_calls_during { page.execute_script("$('#trigger-link').trigger('click')") }
      insert_modal_frame(container: content_selector, id: 'nested-modal-frame')
      form_calls = count_ajax_calls_during { page.execute_script("$('#trigger-form').trigger('submit')") }

      expect([link_calls, form_calls, page.evaluate_script('window.ajaxModalInstance === undefined')]).to eq([1, 1, true])
    end

    # The second frame is not nested, so only the other-instance guard keeps it from listening.
    it 'ignores a second modal frame while another connected frame owns the shared instance' do
      open_modal_and_wait_until_shown
      add_link_and_form_triggers
      original_instance_frame = 'window.ajaxModalInstance.modalElement.id'

      insert_modal_frame(container: 'body', id: 'second-modal-frame')
      link_calls = count_ajax_calls_during { page.execute_script("$('#trigger-link').trigger('click')") }
      form_calls = count_ajax_calls_during { page.execute_script("$('#trigger-form').trigger('submit')") }

      expect([link_calls, form_calls, page.evaluate_script(original_instance_frame)]).to eq([1, 1, 'ajax-modal'])
    end
  end

  describe 'close button', js: true do
    let(:report_definition) { create(:touch_point_report, url: 'warehouse_reports/rrh', name: 'rrh') }
    let!(:collection) { create(:collection).tap { |collection| collection.set_viewables({ reports: [report_definition.id] }) } }

    def close_button_size
      page.evaluate_script(<<~JS)
        (function() {
          var rect = document.querySelector('#{content_selector} [data-ajax-modal-close]').getBoundingClientRect();
          return [Math.round(rect.width), Math.round(rect.height)];
        })()
      JS
    end

    it 'renders an outcomes drill-down close button at the size of other modal responses' do
      open_modal_and_wait_until_shown
      default_size = close_button_size

      page.execute_script("window.ajaxModalInstance.loadUrl('#{clients_warehouse_reports_rrh_index_path(metric: :enrolled_clients)}')")
      expect(page).to have_css(content_selector, text: /supporting data/i)

      expect(close_button_size).to eq(default_size)
    end
  end

  describe 'redirect response', js: true do
    let(:target_path) { admin_collections_path }

    before { open_modal_and_wait_until_shown }

    it 'navigates to a same-origin redirect from the modal response' do
      render_redirect_response(target_path)

      expect(page).to have_current_path(target_path)
    end

    it 'navigates to a same-origin redirect with several query params' do
      render_redirect_response("#{admin_collection_path(collection)}?a=1&b=2")

      expect(page).to have_current_path(/collections\/\d+\?a=1&b=2\z/, url: false)
    end

    [
      ['cross-origin', 'https://example.com/landing'],
      ['javascript:', 'javascript:void(0)'],
      ['protocol-relative cross-origin', '//example.com/landing'],
    ].each do |label, target|
      it "ignores a #{label} redirect from the modal response and closes the modal" do
        expect_redirect_refused(target)
      end
    end

    # A blob: url from this page has the page's origin, so only the protocol check refuses it.
    it 'ignores a same-origin blob: redirect from the modal response and closes the modal' do
      blob_url = page.evaluate_script("URL.createObjectURL(new Blob(['x'], { type: 'text/html' }))")
      expect(blob_url).to start_with("blob:#{page.evaluate_script('window.location.origin')}/")

      expect_redirect_refused(blob_url)
    end

    describe 'with a fragment-only target, which navigates synchronously' do
      let(:target_path) { '#b7-probe' }

      it 'does not navigate for a redirect element outside the modal content' do
        render_redirect_response(target_path, container: 'body')
        wait_for_controller('#redirect-probe', 'ajax-modal-redirect')

        expect(page.evaluate_script('window.location.hash')).to eq('')
      end

      it 'does not navigate for a redirect element inside modal-like markup that is not the modal frame' do
        page.execute_script(<<~JS)
          var frame = document.createElement('div');
          frame.id = 'ajax-modal';
          frame.className = 'not-the-frame';
          frame.innerHTML = '<div data-ajax-modal-content></div>';
          document.body.appendChild(frame);
        JS
        render_redirect_response(target_path, container: '.not-the-frame [data-ajax-modal-content]')
        wait_for_controller('#redirect-probe', 'ajax-modal-redirect')

        expect(page.evaluate_script('window.location.hash')).to eq('')
      end

      it 'navigates for the same redirect element inside the modal content' do
        render_redirect_response(target_path)
        wait_for_controller('#redirect-probe', 'ajax-modal-redirect')

        expect(page.evaluate_script('window.location.hash')).to eq('#b7-probe')
      end
    end
  end
end
