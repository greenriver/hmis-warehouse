###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require_relative 'sentry_sql_filter'
require_relative 'sentry_text_filter'

# Removes names, SSNs and birth dates from Sentry error and transaction events, and keeps record IDs.
# Values are dropped from the places user input lands (SQL, request params, job arguments, query
# strings). In the remaining text, the values the request sent and anything shaped like an SSN or a
# date are replaced.
#
# Must return the event itself, not a Hash -- sentry-ruby 6.x silently discards the event if
# `before_send` returns anything other than the event type it was given. Breadcrumbs and context
# values are shared with the running request, so they are replaced and never changed in place.
class SentryEventFilter
  MASK = SentryTextFilter::MASK
  MAX_DEPTH = 10
  SPAN_SQL_LIMIT = 1.kilobyte

  # Set by config/initializers/sentry.rb
  BOOT_TAGS = [:client, :container_variant, :target_group_name, :dev_user, :cluster_type, :service].freeze

  ID_KEY = /(?:\A|_)ids?\z|[a-z0-9]Ids?\z|IDs?\z/
  ROUTING_KEYS = ['controller', 'action', 'format', 'operationName', 'locale'].freeze
  ROUTING_VALUE = /\A[\w\/:.-]{1,100}\z/
  PAGE_KEYS = ['page', 'per_page'].freeze
  # Params whose values are ordinary words chosen by the app, such as ENROLLMENT or desc
  OPTION_KEY = /(?:\A|_|[a-z0-9])(?:role|type|sort|order|direction|status)(?:e?s)?\z/i
  OPTION_KEYS = [*ROUTING_KEYS, *PAGE_KEYS, 'query', 'commit', 'button', '_method', 'utf8', 'authenticity_token'].freeze

  # The sampling context keys sentry-ruby sets, apart from the transaction name. Any other key comes
  # from the incoming baggage header.
  SAMPLING_KEYS = ['trace_id', 'sample_rate', 'sample_rand', 'sampled', 'environment', 'release', 'public_key', 'org_id'].freeze

  # Where Rack and Rails keep the params they have parsed. The first holds all of them.
  ALL_PARAMS = 'action_dispatch.request.parameters'
  PARTIAL_PARAMS = ['action_dispatch.request.query_parameters', 'action_dispatch.request.request_parameters'].freeze
  HINT_KEY = :submitted_terms

  # A form body sent with the wrong content type is parsed as one long key
  PARAM_KEY = /\A[\w.:\[\]-]{1,64}\z/

  # Keys that hold an SSN or birth date, so an ID nested under one is not a record ID
  PERSONAL_NUMBER_KEY = /ssn|dob|birth/i

  REPORT_DATE_KEYS = ['start', 'end', 'start_date', 'end_date'].freeze
  NAMESPACED_CLASS = /\A[A-Z]\w*(?:::[A-Z]\w*)+\z/
  GLOBAL_ID = /\Agid:\/\/[\w-]+\/[\w:]+\/(?!\d{9}\z)[\w-]+\z/

  # Values that can look like an SSN or a date but identify a trace, job, connection or time
  SYSTEM_KEY = /\A(?:trace_id|span_id|parent_span_id|event_id|release|request_id|job_id|provider_job_id|delayed_job\.id|locked_by|connection_id|timestamp|\w+_at)\z/
  DROPPED_KEYS = ['handler', 'body', 'query', 'http.query'].freeze

  def self.install(config, filter_parameters: Rails.application.config.filter_parameters - [:email])
    filter = new(filter_parameters)
    config.before_send = filter.method(:call)
    config.before_send_transaction = filter.method(:call)

    processors = Sentry::Scope.global_event_processors
    processors.reject! { |processor| processor.is_a?(Method) && processor.receiver.is_a?(self) }
    processors << filter.method(:read_request)
  end

  def initialize(filter_parameters)
    @key_filter = ActiveSupport::ParameterFilter.new(filter_parameters, mask: MASK)
    @sql_filter = SentrySqlFilter.new(sensitive_key: method(:sensitive_key?))
    @pattern_filter = SentryTextFilter.new(sql_filter: @sql_filter)
  end

  # An event processor, which runs in the thread of the request. #call can run in another thread
  # after the request has ended, and the breadcrumb that holds the params can be gone or have some of
  # them masked. The hint is passed on to #call and is not sent.
  def read_request(event, hint)
    env = Sentry.get_current_scope.rack_env || {}
    params = env[ALL_PARAMS] ? [env[ALL_PARAMS]] : env.values_at(*PARTIAL_PARAMS).compact
    hint[HINT_KEY] = submitted_terms(params)
    event
  rescue StandardError => e
    log_failure(e)
    reduce(event)
    event
  end

  def call(event, hint)
    filter_event(event, (hint || {}).fetch(HINT_KEY, []))
    event
  rescue StandardError => e
    # An error raised here would lose the report and could not itself be reported, so send what is
    # known to be safe instead.
    log_failure(e)
    reduce(event)
    event
  end

  private

  # The error message is left out, because it can quote the event
  def log_failure(error)
    Rails.logger.error("SentryEventFilter failed: #{error.class} #{error.backtrace&.first}")
  end

  def filter_event(event, request_terms)
    text = SentryTextFilter.new(sql_filter: @sql_filter, terms: request_terms | submitted_terms(event_params(event)))

    event.message = text.call(event.message.to_s)
    event.extra = clean_hash(event.extra, text)
    event.contexts = clean_hash(event.contexts, text)
    event.tags = clean_hash(event.tags, @pattern_filter)
    event.user = @key_filter.filter(event.user)
    event.transaction = @pattern_filter.call(event.transaction) if event.transaction
    event.fingerprint = clean_value(:fingerprint, event.fingerprint, @pattern_filter, 0)
    event.dynamic_sampling_context &&= filter_sampling_context(event.dynamic_sampling_context)
    event.breadcrumbs = filter_breadcrumbs(event.breadcrumbs, text) if event.breadcrumbs
    filter_request(event.request) if event.request
    exception_values(event).each { |exception| exception.value = text.call(exception.value.to_s) }
    event.spans = event.spans.map { |span| filter_span(span, text) } if event.respond_to?(:spans)
  end

  # Values such as public_key pass unchanged, although the key filter matches their names
  def filter_sampling_context(context)
    filtered = context.slice(*SAMPLING_KEYS)
    filtered['transaction'] = @pattern_filter.call(context['transaction']) if context['transaction']
    filtered
  end

  def filter_breadcrumbs(breadcrumbs, text)
    filtered = Sentry::BreadcrumbBuffer.new(0)
    filtered.buffer = breadcrumbs.members.map do |crumb|
      Sentry::Breadcrumb.new(
        category: crumb.category,
        data: crumb.data.is_a?(Hash) ? clean_hash(crumb.data, text) : {},
        message: crumb.message && text.call(crumb.message),
        timestamp: crumb.timestamp,
        level: crumb.level,
        type: crumb.type,
      )
    end
    filtered
  end

  def filter_request(request)
    request.url &&= @pattern_filter.call(request.url)
    request.headers = clean_hash(request.headers || {}, @pattern_filter)
    request.env = clean_hash(request.env || {}, @pattern_filter)
    request.data &&= request.data.is_a?(Hash) ? mask_params(request.data) : MASK
    request.query_string = nil
    request.cookies = nil
  end

  def filter_span(span, text)
    description = span[:description]
    if description
      sql = span[:op].to_s.start_with?('db.sql')
      description = sql ? @sql_filter.call(description, limit: SPAN_SQL_LIMIT) : text.call(description)
    end
    span.merge(
      description: description,
      tags: clean_hash(span[:tags] || {}, text),
      data: clean_hash(span[:data] || {}, text),
    )
  end

  def clean_hash(hash, text, depth = 0)
    return MASK if depth >= MAX_DEPTH

    hash.to_h do |key, value|
      [key.is_a?(String) ? text.call(key) : key, clean(key.to_s, value, text, depth + 1)]
    end
  end

  def clean(key, value, text, depth)
    return MASK if sensitive_key?(key) || DROPPED_KEYS.include?(key)
    return value if SYSTEM_KEY.match?(key) && (value.is_a?(String) || value.is_a?(Integer))

    case key
    when 'params' then mask_params(value)
    when 'arguments' then mask_arguments(value)
    when 'sql' then value.is_a?(String) ? @sql_filter.call(value) : clean_value(key, value, text, depth)
    # Search terms are not removed here, because they can match part of a file or method name
    when 'backtrace' then clean_value(key, value, @pattern_filter, depth)
    else clean_value(key, value, text, depth)
    end
  end

  def clean_value(key, value, text, depth)
    case value
    when Hash then clean_hash(value, text, depth)
    when Array, Set then depth >= MAX_DEPTH ? MASK : value.map { |item| clean(key, item, text, depth + 1) }
    when String then text.call(value)
    when Integer then nine_digits?(value) ? MASK : value
    when nil, true, false, Float, Symbol, Time then value
    else MASK
    end
  end

  def mask_params(params)
    mask('params', params) { |key, value| keep_param?(key, value) }
  end

  def mask_arguments(arguments)
    mask('arguments', arguments) { |key, value| keep_argument?(key, value) }
  end

  # Keeps the structure of user input, and the values the block accepts
  def mask(key, value, depth = 0, &keep)
    return value if value.in?([nil, true, false, ''])

    unless sensitive_key?(key) || depth >= MAX_DEPTH
      case value
      when Hash then return mask_hash(key, value, depth, &keep)
      when Array then return value.map { |item| mask(key, item, depth + 1, &keep) }
      else return value if yield(key, value)
      end
    end

    MASK
  end

  def mask_hash(parent_key, hash, depth, &keep)
    hash.to_h do |key, value|
      name = key.to_s
      # ActiveJob wraps dates and other objects as { _aj_serialized: class, value: ... }
      value_key = name == 'value' && hash.key?('_aj_serialized') ? parent_key : name
      [filter_param_name(key), mask(value_key, value, depth + 1, &keep)]
    end
  end

  def filter_param_name(key)
    name = key.to_s
    return MASK unless PARAM_KEY.match?(name)

    filtered = @pattern_filter.call(name)
    filtered == name ? key : filtered
  end

  def keep_param?(key, value)
    return record_id?(value) if ID_KEY.match?(key)
    return value.to_s.match?(/\A\d{1,6}\z/) if PAGE_KEYS.include?(key)

    ROUTING_KEYS.include?(key) && ROUTING_VALUE.match?(value.to_s)
  end

  def keep_argument?(key, value)
    case value
    when Integer then !nine_digits?(value)
    when Float, Symbol, Time then true
    when Date then REPORT_DATE_KEYS.include?(key)
    when String
      (ID_KEY.match?(key) && record_id?(value)) ||
        (REPORT_DATE_KEYS.include?(key) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)) ||
        NAMESPACED_CLASS.match?(value) ||
        GLOBAL_ID.match?(value)
    end
  end

  def record_id?(value)
    (value.is_a?(String) || value.is_a?(Integer)) && SentrySqlFilter::ID_VALUE.match?(value.to_s.strip)
  end

  def nine_digits?(integer)
    integer.abs.to_s.size == 9
  end

  def sensitive_key?(key)
    return false if key == 'middleware'

    @key_filter.filter_param(key, nil) == MASK
  end

  # Params recorded in the event itself
  def event_params(event)
    params = event.breadcrumbs ? event.breadcrumbs.members.filter_map { |crumb| crumb.data[:params] if crumb.data.is_a?(Hash) } : []
    params << event.request.data if event.request&.data.is_a?(Hash)
    params
  end

  # The values in a list of params that must not appear in the text of an event
  def submitted_terms(params)
    params.each_with_object([]) { |values, terms| collect_terms('params', values, terms) }.uniq
  end

  def collect_terms(key, value, terms, sensitive: false, personal_number: false, depth: 0)
    return if depth > MAX_DEPTH || OPTION_KEYS.include?(key)

    sensitive_name = sensitive_key?(key)
    # An ID under most sensitive keys, such as the id of a phone number, is still a record ID
    keep = !sensitive_name && (sensitive ? !personal_number && ID_KEY.match?(key) && record_id?(value) : record_id?(value) || OPTION_KEY.match?(key))
    nested = { sensitive: sensitive || sensitive_name, personal_number: personal_number || PERSONAL_NUMBER_KEY.match?(key), depth: depth + 1 }
    case value
    when Hash then value.each { |name, item| collect_terms(name.to_s, item, terms, **nested) }
    when Array then value.each { |item| collect_terms(key, item, terms, **nested) }
    when String, Integer then terms << value.to_s unless keep
    end
  end

  def exception_values(event)
    event.respond_to?(:exception) && event.exception ? event.exception.values : []
  end

  # Leaves the exception class, stack trace, release, environment, boot tags and trace IDs
  def reduce(event)
    event.message = ''
    event.extra = {}
    event.user = {}
    event.contexts = { trace: (event.contexts[:trace] || {}).slice(:trace_id, :span_id) }
    event.tags = event.tags.slice(*BOOT_TAGS).merge(event_filter: 'failed')
    event.transaction = nil
    event.fingerprint = []
    event.breadcrumbs = nil
    event.attachments = []
    event.dynamic_sampling_context = nil
    [:url, :method, :data, :query_string, :cookies, :headers, :env].each { |field| event.request.public_send("#{field}=", nil) } if event.request
    exception_values(event).each { |exception| exception.value = MASK }
    return unless event.respond_to?(:spans)

    event.spans = []
    event.measurements = {}
    event.profile = nil
  end
end
