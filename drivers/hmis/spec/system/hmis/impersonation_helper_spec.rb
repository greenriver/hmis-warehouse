###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'HMIS impersonation helper', type: :system do
  let!(:ds1) { GrdaWarehouse::DataSource.hmis.find_by!(hmis: 'localhost') }
  let!(:admin) { create(:hmis_user, data_source: ds1, first_name: 'Alexandra', last_name: 'Admin') }
  let!(:provider) { create(:hmis_user, data_source: ds1, first_name: 'Paul', last_name: 'Provider') }
  let!(:admin_access_control) { create_access_control(admin, ds1) }
  let!(:provider_access_control) { create_access_control(provider, ds1, with_permission: [:can_view_clients]) }
  let!(:held_request_loaded_session) { Concurrent::Event.new }
  let!(:impersonation_session_written) { Concurrent::Event.new }
  let!(:stale_session_written) { Concurrent::Event.new }

  before { sign_in(admin) }

  it 'ends impersonation when a request that read the session before the DELETE finishes after it' do
    hold_overlapping_request(:destroy)
    with_user_impersonated(provider.id) do
      overlap_next_impersonation_request('DELETE')
    end

    expect(stale_session_written).to be_set
    expect(hmis_session_state).to include('impersonating' => false, 'name' => admin.full_name)
    expect(page).to have_content(admin.full_name)
    expect(page).not_to have_content("Acting as #{provider.full_name}")
  end

  it 'starts impersonation when a request that read the session before the POST finishes after it' do
    hold_overlapping_request(:create)
    overlap_next_impersonation_request('POST')

    with_user_impersonated(provider.id) do
      expect(stale_session_written).to be_set
      expect(hmis_session_state).to include('impersonating' => true, 'name' => provider.full_name)
      expect(page).to have_content("Acting as #{provider.full_name}")
    end
  end

  # Orders the two session writes at the store: the impersonation request writes first, then
  # waits for the held GET /hmis/user.json to write its older copy over it. Stubs are
  # any_instance because Rails builds the controllers and session store inside the server thread.
  def hold_overlapping_request(impersonation_action)
    loaded = held_request_loaded_session
    impersonation_written = impersonation_session_written
    stale_written = stale_session_written

    allow_any_instance_of(Hmis::UsersController).to receive(:show).and_wrap_original do |original, *args|
      loaded.set if original.receiver.request.headers['X-Hold-Response'].present?
      original.call(*args)
    end

    allow_any_instance_of(Hmis::ImpersonationsController).to receive(impersonation_action).and_wrap_original do |original, *args|
      raise 'held request never loaded the session' unless loaded.wait(5)

      original.call(*args)
    end

    allow_any_instance_of(ActionDispatch::Session::RedisStore).to receive(:write_session).and_wrap_original do |original, req, *rest|
      if req.get_header('HTTP_X_HOLD_RESPONSE').present? && !stale_written.set?
        raise 'impersonation request never wrote its session' unless impersonation_written.wait(5)

        original.call(req, *rest).tap { stale_written.set }
      elsif req.path == '/hmis/impersonations' && loaded.set? && !impersonation_written.set?
        result = original.call(req, *rest)
        impersonation_written.set
        raise 'held request never wrote its stale session' unless stale_written.wait(5)

        result
      else
        original.call(req, *rest)
      end
    end
  end

  def overlap_next_impersonation_request(http_method)
    page.execute_script(<<~JS, http_method)
      const target = arguments[0];
      const originalFetch = window.fetch;
      window.fetch = function(url, opts = {}) {
        if (url === '/hmis/impersonations' && opts.method === target) {
          window.fetch = originalFetch;
          originalFetch('/hmis/user.json', { headers: { 'X-Hold-Response': '1' } });
        }
        return originalFetch(url, opts);
      };
    JS
  end

  def hmis_session_state
    page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1];
      fetch('/hmis/user.json').then((r) => r.json()).then(done);
    JS
  end
end
