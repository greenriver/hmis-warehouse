// Removes SSNs, dates without a time, URL query strings and element labels from browser error
// reports, and keeps record IDs. The Ruby counterparts are lib/util/sentry_event_filter.rb and
// lib/util/sentry_text_filter.rb.
//
// The patterns capture the preceding character because a lookbehind is a syntax error in Safari
// before 16.4, which would stop the whole bundle from loading.

const MASK = '[FILTERED]';
const MAX_DEPTH = 5;

const URL_KEYS = ['url', 'from', 'to', 'http.url', 'http.target', 'Referer'];
const DROPPED_KEYS = ['http.query', 'http.fragment'];
const INIT_TAGS = ['hostname', 'service'];
const REDUCED_FIELDS = ['event_id', 'type', 'timestamp', 'start_timestamp', 'platform', 'level', 'release', 'environment'];

const URL_WITH_QUERY = /((?:\b[a-z][a-z\d+.-]{0,20}:\/\/|(?:^|[^\w/.])\/)[^\s?#]*)[?#]\S*/gi;
// The query of a value that is only a URL, or a method and URL, can hold unescaped spaces
const LEADING_URL_WITH_QUERY = /^((?:[A-Z]+ )?(?:[a-z][a-z\d+.-]{0,20}:\/)?\/[^\s?#]*)[?#][\s\S]*$/;

const SSN = /(^|[^\w.-])(?:\d{3}([-. ])\d{2}\2\d{4}|\d{9})(?![\w-])/g;
const MIDNIGHT = '[T ]00:00(?::00(?:\\.0+)?)?(?: ?(?:Z|UTC|GMT))?(?: ?[+-]\\d{2}:?\\d{2})?(?![\\d:]|\\.\\d)';
const DATE_ONLY = `(?:${MIDNIGHT}|(?![\\w-]|[T ]\\d{1,2}:\\d{2}))`;
const DATES = [
  `(^|[^\\w-])\\d{4}-\\d{2}-\\d{2}${DATE_ONLY}`,
  // Not part of a path, such as exports/2026/12/24/clients.csv, but can be the end of a range
  `(^|\\.\\.|[^\\w/.-])\\d{4}/\\d{1,2}/\\d{1,2}${DATE_ONLY}(?!/)`,
  `(^|[^\\w/-])\\d{1,2}([/-])\\d{1,2}\\2\\d{4}${DATE_ONLY}`,
  `(^|\\W)(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)(?:, \\d{1,2} [A-Z][a-z]{2}| [A-Z][a-z]{2} \\d{1,2}) \\d{4}${DATE_ONLY}`,
  // The default format in config/initializers/time.rb
  '(^|\\W)(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) {1,2}\\d{1,2}, \\d{4}(?: 12:00 am\\b|(?!\\w| {1,2}\\d{1,2}:\\d{2}))',
].map((source) => new RegExp(source, 'g'));
// The SDK cuts long messages and adds "...", which can leave part of an SSN or date at the end
const CUT_NUMBER = /\d[\d ./-]{0,10}\.{3}$/;

// Values are not escaped, so one ends where another attribute, a child element or the end follows
const ELEMENT_ATTRIBUTE = /\[([\w-]+)="[\s\S]*?(?:"\](?=\[| > |$)|$)/g;

const filterText = (text) => {
  const withoutQueries = String(text).replace(LEADING_URL_WITH_QUERY, '$1').replace(URL_WITH_QUERY, '$1');
  return [SSN, ...DATES]
    .reduce((result, pattern) => result.replace(pattern, `$1${MASK}`), withoutQueries)
    .replace(CUT_NUMBER, '...');
};

const filterUrl = (url) => filterText(String(url).split(/[?#]/)[0]);

const clean = (value, key, depth = 0) => {
  if (DROPPED_KEYS.includes(key) || depth > MAX_DEPTH) return MASK;
  if (value === null || value === undefined || typeof value === 'boolean') return value;
  if (typeof value === 'number') return /^-?\d{9}$/.test(value) ? MASK : value;
  if (typeof value === 'string') return URL_KEYS.includes(key) ? filterUrl(value) : filterText(value);
  if (Array.isArray(value)) return value.map((item) => clean(item, key, depth + 1));
  if (typeof value === 'object') return cleanObject(value, depth + 1);
  return MASK;
};

const cleanObject = (object, depth = 0) => Object.keys(object).reduce(
  (result, key) => ({ ...result, [key]: clean(object[key], key, depth) }), {},
);

const pick = (object, keys) => keys.reduce(
  (result, key) => (object && object[key] !== undefined ? { ...result, [key]: object[key] } : result), {},
);

// The file of an inline script is the page URL
const filterFrame = (frame) => ({
  ...frame,
  ...(frame.filename && { filename: filterUrl(frame.filename) }),
  ...(frame.abs_path && { abs_path: filterUrl(frame.abs_path) }),
});

const filterException = (exception, filterValue) => ({
  ...exception,
  value: filterValue(exception.value),
  ...(exception.stacktrace && {
    stacktrace: { ...exception.stacktrace, frames: (exception.stacktrace.frames || []).map(filterFrame) },
  }),
});

const filterSpan = (span) => {
  const data = typeof span.toJSON === 'function' ? span.toJSON() : span;
  const isRequest = /^(?:http|resource)/.test(data.op || '');
  return {
    ...data,
    ...(data.description && { description: isRequest ? filterUrl(data.description) : filterText(data.description) }),
    ...(data.data && { data: cleanObject(data.data) }),
    ...(data.tags && { tags: cleanObject(data.tags) }),
  };
};

// An object in extra is a value passed to the SDK, such as a rejected response
const filterExtra = (extra) => Object.keys(extra).reduce((result, key) => {
  const value = extra[key];
  return { ...result, [key]: value !== null && typeof value === 'object' ? MASK : clean(value, key) };
}, {});

const filterMetadata = (metadata) => {
  const context = metadata.dynamicSamplingContext;
  if (!context || !context.transaction) return metadata;

  return { ...metadata, dynamicSamplingContext: { ...context, transaction: filterText(context.transaction) } };
};

const filterFields = (event) => ({
  ...event,
  ...(event.message && { message: filterText(event.message) }),
  ...(event.logentry && { logentry: { message: filterText(event.logentry.message) } }),
  ...(event.transaction && { transaction: filterText(event.transaction) }),
  ...(event.request && {
    request: {
      ...(event.request.url && { url: filterUrl(event.request.url) }),
      ...(event.request.headers && { headers: cleanObject(event.request.headers) }),
    },
  }),
  ...(event.exception && {
    exception: { values: (event.exception.values || []).map((item) => filterException(item, (value) => value && filterText(value))) },
  }),
  ...(event.extra && { extra: filterExtra(event.extra) }),
  ...(event.contexts && { contexts: cleanObject(event.contexts) }),
  ...(event.tags && { tags: cleanObject(event.tags) }),
  ...(event.spans && { spans: event.spans.map(filterSpan) }),
  ...(event.sdkProcessingMetadata && { sdkProcessingMetadata: filterMetadata(event.sdkProcessingMetadata) }),
});

const reduceEvent = (event) => ({
  ...pick(event, REDUCED_FIELDS),
  tags: { ...pick(event.tags, INIT_TAGS), event_filter: 'failed' },
  ...(event.contexts && { contexts: { trace: pick(event.contexts.trace, ['trace_id', 'span_id']) } }),
  ...(event.exception && {
    exception: {
      values: event.exception.values.map((item) => filterException(pick(item, ['type', 'stacktrace']), () => MASK)),
    },
  }),
  ...(event.type === 'transaction' && { spans: [] }),
});

const attempt = (action, fallback) => {
  try {
    return action();
  } catch (error) {
    return fallback(error);
  }
};

const filterCrumbFields = (breadcrumb) => {
  const { category = '', message, data } = breadcrumb;
  const isElement = category.startsWith('ui.');
  return {
    ...breadcrumb,
    ...(message && { message: filterText(isElement ? message.replace(ELEMENT_ATTRIBUTE, '[$1]') : message) }),
    ...(data && { data: category === 'console' ? { logger: 'console' } : cleanObject(data) }),
  };
};

// Returns a filtered copy, a reduced copy if filtering fails, or null, which discards the event
export const filterEvent = (event) => attempt(
  () => filterFields(event),
  () => attempt(() => reduceEvent(event), () => null),
);

// Returns a filtered copy, or null, which discards the breadcrumb
export const filterBreadcrumb = (breadcrumb) => attempt(() => filterCrumbFields(breadcrumb), () => null);

export const filterOptions = {
  beforeSend: filterEvent,
  beforeSendTransaction: filterEvent,
  beforeBreadcrumb: filterBreadcrumb,
};
