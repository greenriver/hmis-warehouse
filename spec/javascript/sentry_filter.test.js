import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { describe, test } from 'node:test';
import { filterBreadcrumb, filterEvent, filterOptions } from '../../app/javascript/lib/sentry_filter.js';

// The Ruby filter's spec reads the same cases
const cases = JSON.parse(readFileSync(new URL('../fixtures/files/sentry_filter_cases.json', import.meta.url)));

describe('filterEvent', () => {
  test('reads at least one shared case', () => {
    assert.ok(cases.length > 0);
  });

  for (const { name, input, expected } of cases) {
    test(`filters SSNs and dates: ${name}`, () => {
      assert.equal(filterEvent({ message: input }).message, expected);
    });
  }

  test('removes a number cut off by "..."', () => {
    assert.equal(filterEvent({ message: 'a 900-11...' }).message, 'a ...');
  });

  // The format of Date#toString and Date#toDateString
  test('removes a date written as weekday, month, day and year', () => {
    assert.equal(filterEvent({ message: 'born Tue Jan 01 1980' }).message, 'born [FILTERED]');
  });

  test('removes a midnight timestamp written as weekday, month, day and year', () => {
    assert.equal(filterEvent({ message: 'born Tue Jan 01 1980 00:00:00 GMT+0000' }).message, 'born [FILTERED]');
  });

  test('keeps a timestamp written as weekday, month, day and year with a time of day', () => {
    const message = 'saved Tue Jan 01 1980 10:11:12 GMT+0000';

    assert.equal(filterEvent({ message }).message, message);
  });

  test('filters the message of a logentry', () => {
    assert.deepEqual(filterEvent({ logentry: { message: 'born 1980-01-02' } }).logentry, { message: 'born [FILTERED]' });
  });

  test('filters what a span returns from toJSON', () => {
    const span = { toJSON: () => ({ op: 'http.client', description: 'GET /api?q=Smith' }) };

    assert.deepEqual(filterEvent({ spans: [span] }).spans, [{ op: 'http.client', description: 'GET /api' }]);
  });

  test('drops the query string from the abs_path of a stack frame', () => {
    const event = { exception: { values: [{ stacktrace: { frames: [{ abs_path: 'https://hmis.test/app.js?q=Smith' }] } }] } };

    assert.deepEqual(filterEvent(event).exception.values[0].stacktrace.frames, [{ abs_path: 'https://hmis.test/app.js' }]);
  });

  test('filters each item of an array', () => {
    assert.deepEqual(filterEvent({ contexts: { list: ['born 1980-01-02', 900112222, 5] } }).contexts.list, ['born [FILTERED]', '[FILTERED]', 5]);
  });

  test('replaces values nested past the depth limit', () => {
    const contexts = { a: { b: { c: { d: { e: { f: { g: 'Smith' } } } } } } };

    assert.deepEqual(filterEvent({ contexts }).contexts, { a: { b: { c: { d: { e: { f: { g: '[FILTERED]' } } } } } } });
  });

  test('filters each part of an event and returns a copy', () => {
    const event = {
      transaction: '/clients?q=Smith',
      request: {
        url: 'https://hmis.test/clients?q=Smith#Ann',
        headers: { Referer: 'https://hmis.test/a?q=Ann Smith', 'User-Agent': 'Mozilla/5.0' },
        data: 'Smith',
        cookies: 'q=Smith',
      },
      exception: {
        values: [{ type: 'Error', value: 'born 1980-01-02', stacktrace: { frames: [{ filename: '/clients?q=Smith', lineno: 3 }] } }],
      },
      extra: { note: 'ssn 900-11-2222', client_id: 12345, number: 900112222, response: { name: 'Smith' } },
      contexts: { page: { from: '/clients/5?q=Smith' } },
      tags: { note: 'born 1/2/1980' },
      spans: [{ op: 'http.client', description: 'GET /api/clients?q=Smith', data: { url: '/api?q=Smith', 'http.query': 'q=Smith' } }],
      sdkProcessingMetadata: { dynamicSamplingContext: { public_key: 'abc', transaction: '/clients?q=Smith' } },
    };
    const original = structuredClone(event);

    assert.deepEqual(filterEvent(event), {
      transaction: '/clients',
      request: { url: 'https://hmis.test/clients', headers: { Referer: 'https://hmis.test/a', 'User-Agent': 'Mozilla/5.0' } },
      exception: {
        values: [{ type: 'Error', value: 'born [FILTERED]', stacktrace: { frames: [{ filename: '/clients', lineno: 3 }] } }],
      },
      extra: { note: 'ssn [FILTERED]', client_id: 12345, number: '[FILTERED]', response: '[FILTERED]' },
      contexts: { page: { from: '/clients/5' } },
      tags: { note: 'born [FILTERED]' },
      spans: [{ op: 'http.client', description: 'GET /api/clients', data: { url: '/api', 'http.query': '[FILTERED]' } }],
      sdkProcessingMetadata: { dynamicSamplingContext: { public_key: 'abc', transaction: '/clients' } },
    });
    assert.deepEqual(event, original);
  });
});

describe('the reduced event, sent when filtering fails', () => {
  test('keeps the error type, stack trace, trace IDs and init tags', () => {
    const event = {
      event_id: 'e1',
      level: 'error',
      release: 'abc123',
      get message() { throw new Error('unreadable'); },
      request: { url: '/clients?q=Smith' },
      user: { name: 'Smith' },
      extra: { note: 'Smith' },
      tags: { hostname: 'hmis.test', service: 'frontend', note: 'Smith' },
      contexts: { trace: { trace_id: 't', span_id: 's', description: 'Smith' }, page: { name: 'Smith' } },
      exception: { values: [{ type: 'TypeError', value: 'Smith', stacktrace: { frames: [{ filename: '/app.js?q=Smith' }] } }] },
    };

    assert.deepEqual(filterEvent(event), {
      event_id: 'e1',
      level: 'error',
      release: 'abc123',
      tags: { hostname: 'hmis.test', service: 'frontend', event_filter: 'failed' },
      contexts: { trace: { trace_id: 't', span_id: 's' } },
      exception: { values: [{ type: 'TypeError', value: '[FILTERED]', stacktrace: { frames: [{ filename: '/app.js' }] } }] },
    });
  });

  test('has no spans when it is a transaction', () => {
    const event = { type: 'transaction', transaction: 'Smith', spans: { description: 'Smith' } };

    assert.deepEqual(filterEvent(event), { type: 'transaction', tags: { event_filter: 'failed' }, spans: [] });
  });

  test('is discarded when it cannot be built either', () => {
    const event = { get tags() { throw new Error('unreadable'); } };

    assert.equal(filterEvent(event), null);
  });
});

describe('filterBreadcrumb', () => {
  test('removes element labels from a UI breadcrumb', () => {
    const crumb = { category: 'ui.click', message: 'div.row > a[title="Ann Smith"][type="button"]' };

    assert.deepEqual(filterBreadcrumb(crumb), { category: 'ui.click', message: 'div.row > a[title][type]' });
  });

  test('replaces the data of a console breadcrumb and filters its message', () => {
    const crumb = { category: 'console', message: 'saved 900-11-2222', data: { arguments: ['Smith'], logger: 'console' } };

    assert.deepEqual(filterBreadcrumb(crumb), { category: 'console', message: 'saved [FILTERED]', data: { logger: 'console' } });
  });

  test('drops query strings from data and keeps record IDs', () => {
    const crumb = { category: 'fetch', data: { url: '/clients/5?q=Ann Smith', method: 'GET', status_code: 200, client_id: '12345' } };

    assert.deepEqual(filterBreadcrumb(crumb), {
      category: 'fetch', data: { url: '/clients/5', method: 'GET', status_code: 200, client_id: '12345' },
    });
  });

  test('is discarded when filtering fails', () => {
    const crumb = { category: 'x', get message() { throw new Error('unreadable'); } };

    assert.equal(filterBreadcrumb(crumb), null);
  });
});

describe('filterOptions', () => {
  test('passes events, transactions and breadcrumbs through the filter', () => {
    assert.deepEqual(filterOptions, {
      beforeSend: filterEvent,
      beforeSendTransaction: filterEvent,
      beforeBreadcrumb: filterBreadcrumb,
    });
  });
});
