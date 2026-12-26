import * as Sentry from '@sentry/browser';
import { filterBreadcrumb, filterEvent } from './lib/sentry_filter';

const config = window.sentryConfig || {};
const hostname = window.location.hostname;

if (config.dsn) {
  Sentry.init({
    dsn: config.dsn,
    environment: config.environment || 'development',
    release: config.release,
    initialScope: {
      tags: {
        hostname,
        service: 'frontend',
      },
    },
    // Add integrations here if needed
    allowUrls: [hostname],
    ignoreErrors: [],
    beforeSend: filterEvent,
    beforeSendTransaction: filterEvent,
    beforeBreadcrumb: filterBreadcrumb,
  });

  Sentry.configureScope(
    (scope) => {
      if (config.user) {
        scope.setUser({ id: config.user });
      }
      if (config.true_user_id) {
        scope.setExtra('true_user_id', config.true_user_id);
      }
    },
  );
}

// Export Sentry for use in other files
export default Sentry;
