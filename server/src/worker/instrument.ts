// Sentry for the worker. Loaded before anything else:
// `node --import ./dist/worker/instrument.js dist/worker/index.js`. Without SENTRY_DSN it does nothing.
import { initSentry } from '../lib/sentry.js';

initSentry('worker');
