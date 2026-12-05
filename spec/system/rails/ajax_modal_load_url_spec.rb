###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# AjaxModal#loadUrl is the entry point for JS callers (chart drill-downs)
# that need to show a URL in the shared #ajax-modal.
RSpec.feature 'AjaxModal#loadUrl', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:role) { create(:admin_role, can_edit_collections: true) }
  let!(:collection) { create(:collection) }
  let!(:user) { create(:acl_user) }
  let(:url) { entities_admin_collection_path(collection, entities: :cohorts) }
  let(:content_selector) { '#ajax-modal [data-ajax-modal-content]' }

  before do
    setup_access_control(user, role, collection)
    sign_in_user(user)
    visit admin_collection_path(collection)
  end

  describe 'opening a url', js: true do
    it 'leaves the address bar unchanged' do
      original_href = page.evaluate_script('window.location.href')

      page.execute_script("window.ajaxModalInstance.loadUrl('#{url}')")
      expect(page).to have_css(content_selector, text: 'No data available in table')

      expect(page.evaluate_script('window.location.href')).to eq(original_href)
    end

    it 'opens only the ajax modal and loads the response into it' do
      page.execute_script("window.ajaxModalInstance.loadUrl('#{url}')")

      expect(page).to have_css(content_selector, text: 'No data available in table')
      expect(page).to have_css('.modal.show', count: 1)
      expect(page).to have_css('#ajax-modal.show')
    end

    it 'replaces earlier content with the loading frame before the new response arrives' do
      page.execute_script("window.ajaxModalInstance.loadUrl('#{url}')")
      expect(page).to have_css(content_selector, text: 'No data available in table')
      page.execute_script("$('#{content_selector}').html('<p>sentinel</p>')")

      synchronous_state = page.evaluate_script(<<~JS)
        (function() {
          window.ajaxModalInstance.loadUrl('#{url}');
          var pane = $('#{content_selector}');
          return {
            text: pane.text(),
            hasClose: pane.find('[data-ajax-modal-close]').length,
          };
        })()
      JS

      expect(synchronous_state['text']).to include('Loading')
      expect(synchronous_state['text']).not_to include('sentinel')
      expect(synchronous_state['hasClose']).to eq(1)
      expect(page).to have_css(content_selector, text: 'No data available in table')
    end

    it 'aborts the earlier request when a second url is loaded' do
      first_status = page.evaluate_script(<<~JS)
        (function() {
          var first = window.ajaxModalInstance.loadUrl('#{url}');
          window.ajaxModalInstance.loadUrl('#{url}');
          return first.statusText;
        })()
      JS

      expect(first_status).to eq('abort')
      expect(page).to have_css(content_selector, text: 'No data available in table')
    end

    it 'aborts the request when the modal finishes hiding' do
      page.execute_script(<<~JS)
        $('#ajax-modal').one('shown.bs.modal', function() { this.setAttribute('data-shown', 'true'); });
        window.ajaxModalInstance.loadUrl('#{url}');
      JS
      expect(page).to have_css('#ajax-modal[data-shown]')
      page.execute_script(<<~JS)
        window.__abortCalls = 0;
        window.__req = window.ajaxModalInstance.loadUrl('#{url}');
        var originalAbort = window.__req.abort;
        window.__req.abort = function() {
          window.__abortCalls += 1;
          return originalAbort.apply(this, arguments);
        };
        $('#ajax-modal').one('hidden.bs.modal', function() { this.setAttribute('data-hidden', 'true'); });
        window.ajaxModalInstance.close();
      JS
      expect(page).to have_css('#ajax-modal[data-hidden]', visible: :all)

      expect(page.evaluate_script('window.__abortCalls')).to be >= 1
    end

    it 'refuses a cross-origin url without opening the modal or sending a request' do
      result = page.evaluate_script(<<~JS)
        (function() {
          var calls = 0;
          var originalAjax = $.ajax;
          $.ajax = function() { calls += 1; return originalAjax.apply($, arguments); };
          var request = window.ajaxModalInstance.loadUrl('https://example.com/x');
          $.ajax = originalAjax;
          return { calls: calls, returned: request === undefined };
        })()
      JS

      expect(result).to eq('calls' => 0, 'returned' => true)
      expect(page).to have_no_css('#ajax-modal.show')
    end
  end
end
