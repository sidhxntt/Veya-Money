// Sentry for the API. Loaded before anything else: `node --import ./dist/instrument.js dist/index.js`
// (the npm scripts and the Dockerfile do this), and imported again at the top of index.ts as a fallback.
// Without SENTRY_DSN it does nothing.
import { initSentry } from './lib/sentry.js';

initSentry('api');
