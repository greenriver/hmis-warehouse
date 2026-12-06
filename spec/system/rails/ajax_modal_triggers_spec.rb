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

  # Replaces the modal content with a redirect response, as the server renders it.
  def render_redirect_response(target, container: content_selector)
    page.execute_script(<<~JS)
      var holder = $('#{container}');
      var el = document.createElement('div');
      el.setAttribute('data-controller', 'ajax-modal-redirect');
      el.setAttribute('data-ajax-modal-redirect-url-value', #{target.to_json});
      holder.append(el);
    JS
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

  def insert_nested_modal_frame
    page.execute_script(<<~JS)
      $('#nested-frame').remove();
      var nested = document.createElement('div');
      nested.id = 'ajax-modal';
      nested.className = 'modal';
      nested.setAttribute('data-ajax-modal', '');
      nested.setAttribute('data-controller', 'ajax-modal');
      nested.innerHTML = '<div id="nested-frame" data-ajax-modal-content=""></div>';
      $('#{content_selector}').append(nested);
    JS
  end

  def count_ajax_calls_during
    page.execute_script(<<~JS)
      window.__ajaxCalls = 0;
      window.__originalAjax = $.ajax;
      $.ajax = function() { window.__ajaxCalls += 1; return window.__originalAjax.apply($, arguments); };
    JS
    yield
    expect(page).to have_css(content_selector, text: modal_text)
    calls = page.evaluate_script('window.__ajaxCalls')
    page.execute_script('$.ajax = window.__originalAjax')
    calls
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

    it 'ignores a modal frame nested in a modal response' do
      open_modal_and_wait_until_shown
      page.execute_script(<<~JS)
        $('body').append('<a id="trigger-link" data-loads-in-ajax-modal href="#{url}">open</a>');
        $('body').append('<form id="trigger-form" data-submits-to-ajax-modal action="#{url}" method="get"></form>');
      JS

      insert_nested_modal_frame
      link_calls = count_ajax_calls_during { page.execute_script("$('#trigger-link').trigger('click')") }
      insert_nested_modal_frame
      form_calls = count_ajax_calls_during { page.execute_script("$('#trigger-form').trigger('submit')") }

      expect([link_calls, form_calls]).to eq([1, 1])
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
      ['javascript:', 'javascript:window.__redirectRan=true'],
      ['protocol-relative cross-origin', '//example.com/landing'],
    ].each do |label, target|
      it "ignores a #{label} redirect from the modal response and closes the modal" do
        original_url = page.current_url

        render_redirect_response(target)

        expect(page).to have_no_css('#ajax-modal.show')
        expect(page.current_url).to eq(original_url)
        expect(page.evaluate_script('window.__redirectRan')).to be_nil
      end
    end

    it 'ignores a redirect element outside the modal content' do
      original_url = page.current_url

      page.execute_script(<<~JS)
        $('body').append('<div id="stray" data-controller="ajax-modal-redirect" data-ajax-modal-redirect-url-value="#{target_path}"></div>');
      JS

      expect(page).to have_css('#stray', visible: :all)
      expect(page).to have_css('#ajax-modal.show')
      expect(page.current_url).to eq(original_url)
    end
  end
end
