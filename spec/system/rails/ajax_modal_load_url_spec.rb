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
    it 'opens only the ajax modal and loads the response into it' do
      page.execute_script("window.ajaxModalInstance.loadUrl('#{url}')")

      expect(page).to have_css('.modal.show', count: 1)
      expect(page).to have_css('#ajax-modal.show')
      expect(page).to have_css(content_selector, text: 'No data available in table')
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
  end
end
