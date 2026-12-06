###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'ajax_modal_rails/redirect_via_js', type: :view do
  let(:attribute) { 'data-ajax-modal-redirect-url-value' }

  def rendered_redirect_url(redirect)
    render template: 'ajax_modal_rails/redirect_via_js', locals: { redirect: redirect }
    Capybara.string(rendered).find('[data-controller="ajax-modal-redirect"]', visible: :all)[attribute]
  end

  it 'passes a redirect url with several query params through to the controller value unchanged' do
    expect(rendered_redirect_url('/a?x=1&y=2')).to eq('/a?x=1&y=2')
  end

  it 'keeps a quote in the redirect url inside the attribute value' do
    expect(rendered_redirect_url('/a?q="1"&r=<2>')).to eq('/a?q="1"&r=<2>')
  end
end
