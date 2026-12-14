###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'HMIS system spec helpers', type: :system do
  let!(:ds1) { GrdaWarehouse::DataSource.hmis.find_by!(hmis: 'localhost') }
  let!(:admin) { create(:hmis_user, data_source: ds1, first_name: 'Alexandra', last_name: 'Admin') }
  let!(:provider) { create(:hmis_user, data_source: ds1, first_name: 'Paul', last_name: 'Provider') }
  let!(:admin_access_control) { create_access_control(admin, ds1) }
  let!(:provider_access_control) { create_access_control(provider, ds1, with_permission: [:can_view_clients]) }

  before { sign_in(admin) }

  it 'raises listing the pending request when the network does not go quiet before the timeout' do
    request_received = Concurrent::Event.new
    release = Concurrent::Event.new
    allow_any_instance_of(Hmis::UsersController).to receive(:show).and_wrap_original do |original, *args|
      if original.receiver.request.headers['X-Hold-Response'].present?
        request_received.set
        release.wait(10)
      end
      original.call(*args)
    end

    begin
      page.execute_script("fetch('/hmis/user.json', { headers: { 'X-Hold-Response': '1' } }).then((r) => r.text())")
      expect(request_received.wait(5)).to be(true)

      expect { wait_for_network_quiet(timeout: 1) }.to raise_error(E2eTests::NetworkStillBusy, /Network still busy after 1s.*hmis\/user\.json/)
    ensure
      release.set
    end
    wait_for_network_quiet
  end

  it 'signs a different user into the extra session when the user changes between calls' do
    other_provider = create(:hmis_user, data_source: ds1, first_name: 'Olive', last_name: 'Other')
    create_access_control(other_provider, ds1, with_permission: [:can_view_clients])

    in_session_as(provider) do
      expect(page).to have_content(provider.full_name)
      expect(page).not_to have_content(other_provider.full_name)
    end

    in_session_as(other_provider) do
      expect(page).to have_content(other_provider.full_name)
      expect(page).not_to have_content(provider.full_name)
    end

    expect(page).to have_content(admin.full_name)
  end

  it 'returns the calling session to its URL including the query string' do
    visit '/?tab=extra'
    expect(page).to have_current_path('/?tab=extra')

    in_session_as(provider) do
      expect(page).to have_content(provider.full_name)
      expect(page).to have_current_path('/?tab=extra')
    end

    expect(page).to have_current_path('/?tab=extra')
  end

  it 'refuses to sign the calling session\'s user into the extra session' do
    expect { in_session_as(admin) { nil } }.to raise_error(ArgumentError, /already signed in as user #{admin.id}\z/)
  end
end
