###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'sentry/test_helper'
require 'sentry/rails/breadcrumb/active_support_logger'

# Initializes Sentry for one example with a dummy transport and the Rails breadcrumb logger,
# filtering events as config/initializers/sentry.rb does.
#
# Source lines around stack frames are part of an event, so generate any value that an example
# expects to be absent instead of writing it as a literal.
RSpec.shared_context 'sentry capture' do
  include Sentry::TestHelper

  before do
    Sentry.init do |config|
      config.dsn = Sentry::TestHelper::DUMMY_DSN
      config.breadcrumbs_logger = []
      config.enabled_patches = []
      config.auto_session_tracking = false
      config.background_worker_threads = 0
      config.release = 'test'
      config.before_send = SentryEventFilter.new(Rails.application.config.filter_parameters - [:email]).method(:call)
    end
    setup_sentry_test
    Sentry::Rails::Breadcrumb::ActiveSupportLogger.inject(Sentry.configuration.rails.active_support_logger_subscription_items)
  end

  after do
    Sentry::Rails::Breadcrumb::ActiveSupportLogger.detach
    teardown_sentry_test
    reset_sentry_globals!
  end

  # The whole of every captured event
  def sentry_payload
    sentry_events.map(&:to_h).to_json
  end
end
