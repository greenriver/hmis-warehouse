###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# No controller redirects a modal request off-origin, so the script examples render the
# redirect_via_js template directly and run its script in the browser.
RSpec.feature 'ajax_modal_rails/redirect_via_js', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:role) { create(:admin_role, can_edit_collections: true) }
  let!(:collection) { create(:collection) }
  let!(:user) { create(:acl_user) }

  def redirect_script(redirect)
    html = ApplicationController.render(
      template: 'ajax_modal_rails/redirect_via_js',
      layout: false,
      locals: { redirect: redirect },
    )
    Nokogiri::HTML.fragment(html).at_css('script').text
  end

  def open_modal
    # Bootstrap ignores hide() while the show transition is running.
    page.execute_script(<<~JS)
      $('#ajax-modal').one('shown.bs.modal', function() { this.setAttribute('data-shown', 'true'); });
      window.ajaxModalInstance.loadUrl('#{entities_admin_collection_path(collection, entities: :cohorts)}');
    JS
    expect(page).to have_css('#ajax-modal[data-shown]')
  end

  before do
    setup_access_control(user, role, collection)
    sign_in_user(user)
    visit admin_collection_path(collection)
  end

  describe 'running the redirect script', js: true do
    it 'navigates to a same-origin path' do
      page.execute_script(redirect_script(admin_collection_path(collection, redirected: 1, tab: 'projects')))

      expect(page).to have_current_path(admin_collection_path(collection, redirected: 1, tab: 'projects'))
    end

    it 'stays on the page and closes the modal for a cross-origin url' do
      original_href = page.evaluate_script('window.location.href')
      open_modal

      page.execute_script(redirect_script('https://example.com/x'))

      expect(page).to have_no_css('#ajax-modal.show')
      expect(page.evaluate_script('window.location.href')).to eq(original_href)
    end
  end

  describe 'a modal request that the controller redirects', js: true do
    let!(:role) { create(:admin_role, can_edit_collections: false) }

    before { visit warehouse_reports_path }

    it 'navigates the page to the redirect target with its flash message' do
      page.execute_script("window.ajaxModalInstance.loadUrl('#{admin_collection_path(collection)}');")

      expect(page).to have_current_path(user.my_root_path)
      expect(page).to have_content('Sorry you are not authorized to do that.')
    end
  end
end
