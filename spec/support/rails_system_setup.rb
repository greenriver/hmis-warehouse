###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Standard Rails application system test setup
# Separate from the React/MUI e2e test infrastructure

# Enable by passing RUN_RAILS_SYSTEM_TESTS
rails_system_enabled = ENV['RUN_RAILS_SYSTEM_TESTS']

if rails_system_enabled
  require 'capybara/cuprite'

  # Configure Rails to serve assets properly in system tests
  ENV['RAILS_SERVE_STATIC_FILES'] = 'true'

  # Configure Capybara for standard Rails testing
  Capybara.configure do |config|
    config.default_max_wait_time = ENV.fetch('FERRUM_DEFAULT_TIMEOUT', 15).to_i # Configurable to match driver timeout
    config.default_normalize_ws = true
    config.ignore_hidden_elements = true
    config.save_path = ENV.fetch('CAPYBARA_ARTIFACTS', './tmp/capybara')
  end

  # Register drivers for Rails tests - fallback to rack_test if Chrome not available
  Capybara.register_driver :rails_cuprite do |app|
    Capybara::Cuprite::Driver.new(
      app,
      window_size: [1200, 800],
      headless: ENV.fetch('CI', 'true') == 'true',
      js_errors: false, # More lenient for standard Rails apps
      # logger: STDOUT, # Uncomment this for more verbose logging of everything the browser is doing
      timeout: ENV.fetch('FERRUM_DEFAULT_TIMEOUT', 30).to_i,           # Configurable timeout for slow asset loading
      process_timeout: ENV.fetch('FERRUM_PROCESS_TIMEOUT', 60).to_i,   # Configurable process timeout
      pending_connection_errors: false, # Ignore pending connection errors
      # Match the browser's timezone to Rails so date defaults/comparisons don't drift by a day
      # when CI runs near the UTC date boundary. Chromium reads TZ from its process env; without
      # this it falls back to the container's system zone (UTC in CI) while Rails uses
      # config.time_zone (America/New_York).
      env: { 'TZ' => Time.zone.tzinfo.identifier },
      browser_options: {
        'no-sandbox' => nil,
        'disable-gpu' => nil,
        'disable-dev-shm-usage' => nil,
        'disable-extensions' => nil,
        'disable-background-timer-throttling' => nil,
        'disable-backgrounding-occluded-windows' => nil,
        'disable-renderer-backgrounding' => nil,
      },
    )
  end

  Capybara.default_driver = :rails_cuprite
  Capybara.javascript_driver = :rails_cuprite
end

# Password from existing user factory
RAILS_SYSTEM_DEFAULT_PASSWORD = Digest::SHA256.hexdigest('abcd1234abcd1234')

# Standard Rails system test helpers
RSpec.shared_context 'RailsSystemHelper' do
  def sign_in_user(user, password: RAILS_SYSTEM_DEFAULT_PASSWORD)
    visit new_user_session_path

    fill_in 'Email', with: user.email
    fill_in 'Password', with: password
    click_button 'Sign In'

    # Leaving the sign-in page means success. Capybara retries this until the redirect lands, so
    # only a failed sign-in waits out the full timeout. Checking for text that is absent on
    # success (the user's name sits in a collapsed menu) cost two full timeouts per sign-in.
    signed_in = page.has_no_current_path?(new_user_session_path)
    unless signed_in
      puts 'Sign in failed - still on sign in page'
      puts page.body if ENV['DEBUG_TESTS']
    end
    signed_in
  end

  def sign_out_user
    # Sign Out sits under the collapsed Account menu at the default window size. Check without
    # waiting so the common case doesn't spend a full timeout looking for a hidden link.
    page.click_link('Account') unless page.has_link?('Sign Out', wait: 0)
    page.click_link('Sign Out')

    # Wait for the sign-out to finish so a following visit can't cut off the DELETE request, and
    # fail here rather than in a later step if sign-out didn't happen
    expect(page).to have_content('Sign In')
  end

  def fill_in_form(form_data = {})
    form_data.each do |field, value|
      case value
      when Date, Time
        fill_in field, with: value.strftime('%m/%d/%Y')
      when TrueClass, FalseClass
        value ? check(field) : uncheck(field)
      else
        fill_in field, with: value
      end
    end
  end

  def select_from_dropdown(option, from:)
    select option, from: from
  end

  def expect_success_message(message = nil)
    if message
      expect(page).to have_content(message)
    else
      expect(page).to have_css('.alert-success, .notice, .success, .flash-success')
    end
  end

  def expect_error_message(message = nil)
    if message
      expect(page).to have_content(message)
    else
      expect(page).to have_css('.alert-danger, .error, .alert, .flash-error')
    end
  end

  def take_screenshot_for_debugging(name = nil)
    screenshot_name = name || "debug_#{Time.current.to_i}"
    screenshot_path = File.join(Capybara.save_path, 'screenshots', "#{screenshot_name}.png")
    page.save_screenshot(screenshot_path) # rubocop:disable Lint/Debugger
    puts "Screenshot saved: #{screenshot_path}"
  end
end

if rails_system_enabled
  RSpec.configure do |config|
    # Include Capybara DSL and helpers for rails_system type
    config.include Capybara::DSL, type: :rails_system
    config.include_context 'RailsSystemHelper', type: :rails_system

    config.before(:each, type: :rails_system) do
      Capybara.current_driver = :rails_cuprite
    end

    config.after(:each, type: :rails_system) do
      Capybara.use_default_driver
    end

    # Create screenshots directory
    config.before(:suite) do
      FileUtils.mkdir_p('tmp/capybara/screenshots/') if rails_system_enabled
    end
  end
end
