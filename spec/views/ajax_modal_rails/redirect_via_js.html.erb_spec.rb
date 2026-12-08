###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'ajax_modal_rails/redirect_via_js', type: :view do
  def rendered_redirect_literal(redirect)
    render template: 'ajax_modal_rails/redirect_via_js', locals: { redirect: redirect }
    Capybara.string(rendered).find('script', visible: :all).text[/var raw = (.+);$/, 1]
  end

  it 'embeds a redirect url with several query params as a JSON string' do
    expect(JSON.parse(rendered_redirect_literal('/a?x=1&y=2'))).to eq('/a?x=1&y=2')
  end

  it 'keeps quotes and angle brackets inside the JSON string without closing the script' do
    literal = rendered_redirect_literal(%(/a?q="1"&r=</script>))

    aggregate_failures do
      expect(literal).not_to include('</script>')
      expect(JSON.parse(literal)).to eq(%(/a?q="1"&r=</script>))
    end
  end
end
