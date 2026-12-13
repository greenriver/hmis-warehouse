###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Reads and writes the Redis-backed session the way the session middleware does, so request specs can
# replay a session write that lands after sign-out.
module SessionStoreHelpers
  def session_cookie_key
    Rails.application.config.session_options.fetch(:key)
  end

  def session_store
    # write_stored_session writes to Redis directly, so it only replays a real write while the app uses that store.
    app_store = Rails.application.config.session_store
    raise "App session store is #{app_store.inspect}, not RedisStore" unless app_store == ActionDispatch::Session::RedisStore

    @session_store ||= ActionDispatch::Session::RedisStore.new(
      ->(_env) { [200, {}, []] },
      Rails.application.config.session_options,
    )
  end

  def session_store_request
    ActionDispatch::Request.new(Rails.application.env_config.deep_dup)
  end

  # Public session id held by the integration session's cookie jar.
  def current_session_id
    cookies[session_cookie_key]
  end

  def read_stored_session(sid)
    _, data = session_store.send(:find_session, session_store_request, Rack::Session::SessionId.new(sid))
    raise "No stored session for #{sid}" if data.blank?

    data.deep_dup
  end

  # Stores +data+ under +sid+ and points the cookie jar at it.
  def write_stored_session(sid, data)
    session_store.send(:write_session, session_store_request, Rack::Session::SessionId.new(sid), data, Rails.application.config.session_options.slice(:expire_after))
    cookies[session_cookie_key] = sid
  end
end
