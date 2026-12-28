###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.feature 'Browser error reports', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:user) { create(:acl_user) }
  # The test server stands in for Sentry. The content security policy allows it as the page's own origin.
  let(:dsn) do
    server = page.server
    "http://public@#{server.host}:#{server.port}/1"
  end

  def configure_dsn(value)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('WAREHOUSE_SENTRY_DSN').and_return(value)
  end

  def throw_in_page(message)
    page.execute_script("setTimeout(() => { throw new Error(#{message.to_json}) })")
  end

  def envelopes
    page.driver.network_traffic.filter_map(&:request).select { |request| request.url.include?('/api/1/envelope/') }.map(&:body)
  end

  # An envelope is lines of JSON: its header, then a header and a payload for each item
  def reported_events
    envelopes.flat_map do |body|
      body.lines.drop(1).map { |line| JSON.parse(line) }.each_slice(2).filter_map { |header, payload| payload if header['type'] == 'event' }
    end
  end

  def wait_for_events
    Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.1 until reported_events.any?
    end
    reported_events
  end

  def wait_for_event
    wait_for_events.sole
  end

  describe 'with a DSN', js: true do
    before { configure_dsn(dsn) }

    it 'reports an uncaught error with the page and the signed-in user' do
      sign_in_user(user)
      visit root_path
      throw_in_page('Could not load record 12345')

      event = wait_for_event

      expect(event.dig('exception', 'values').sole).to include('type' => 'Error', 'value' => 'Could not load record 12345')
      expect(event['user']).to include('id' => user.id)
      expect(event['extra']).to include('true_user_id' => user.id)
      expect(event['tags']).to include('service' => 'frontend', 'hostname' => page.server.host)
      expect(event).to include('environment' => 'test', 'release' => Git.revision)
    end

    it 'reports an error thrown while the other scripts load' do
      # cable_ready is the first script after sentry, and assigns window.CableReady as it loads. The
      # Stimulus controllers assign it again after every script has loaded, so only the first throws.
      page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)
        Object.defineProperty(window, 'CableReady', {
          configurable: true,
          set() {
            delete window.CableReady;
            throw new Error('Failed during load');
          },
        });
      JS
      visit new_user_session_path

      # Later scripts that use CableReady fail too
      event = wait_for_events.first

      expect(event.dig('exception', 'values').sole).to include('type' => 'Error', 'value' => 'Failed during load')
    end

    it 'reports both the impersonated user and the admin' do
      admin = create(:user)
      admin.legacy_roles << create(:admin_role, can_impersonate_users: true)
      sign_in_user(admin)
      visit admin_users_path
      within('tr', text: user.email) do
        click_button 'Actions'
        click_link 'Become'
      end
      expect(page).to have_current_path(root_path)
      throw_in_page('Impersonated error')

      event = wait_for_event

      expect(event['user']).to include('id' => user.id)
      expect(event['extra']).to include('true_user_id' => admin.id)
    end

    it 'removes query strings, SSNs and birth dates from the whole report' do
      sign_in_user(user)
      visit root_path(q: 'Zzsearched')
      throw_in_page('No match for 900-11-2222 born 1980-01-02 in record 12345')

      event = wait_for_event

      expect(event.dig('exception', 'values').sole['value']).to eq('No match for [FILTERED] born [FILTERED] in record 12345')
      expect(event.dig('request', 'url')).to eq("http://#{page.server.host}:#{page.server.port}/")
      expect(envelopes.join).not_to match(/Zzsearched|900-11-2222|1980-01-02/)
    end

    it 'keeps a clicked element in the report without its label' do
      visit new_user_session_path
      page.execute_script(<<~JS)
        const button = document.createElement('button');
        button.type = 'button';
        button.title = 'Zzlabel Client';
        button.textContent = 'Open';
        document.body.prepend(button);
      JS
      click_button 'Open'
      throw_in_page('Error after a click')

      event = wait_for_event

      click = event['breadcrumbs'].select { |breadcrumb| breadcrumb['category'] == 'ui.click' }.sole
      expect(click['message']).to end_with('button[type][title]')
      expect(envelopes.join).not_to include('Zzlabel')
    end

    it 'reports an error on the sign-in page without a user' do
      visit new_user_session_path
      throw_in_page('Signed out error')

      event = wait_for_event

      expect(event.dig('exception', 'values').sole['value']).to eq('Signed out error')
      expect(event.fetch('user', {})).not_to include('id')
    end
  end

  it 'sends nothing without a DSN', js: true do
    configure_dsn(nil)
    visit new_user_session_path
    throw_in_page('Not reported')

    # Reports are sent within a few milliseconds of the error
    sleep 1
    expect(page.driver.network_traffic).not_to be_empty
    expect(envelopes).to be_empty
  end
end
