import './instrument.js'; // first: Sentry (a no-op without SENTRY_DSN)
import { createApp } from './app.js';
import { config } from './config.js';
import { prisma } from './lib/db.js';
import { seedOnBoot } from './lib/demoSeed.js';
import { logger } from './lib/logger.js';
import { redis } from './lib/queue.js';
import { closeSentry } from './lib/sentry.js';

const server = createApp().listen(config.PORT, () => logger.info(`API on http://localhost:${config.PORT}`));
// A slow or stuck client can't hold a connection for ever. Wren's stream is the longest request (under a minute).
server.requestTimeout = 90_000;
server.headersTimeout = 20_000;
// Longer than a load balancer's idle timeout (usually 60 s), so it never reuses a socket this side closed.
server.keepAliveTimeout = 65_000;

// Development: put the demo account back whenever prisma/seed-data.json changes (or the database was wiped).
void seedOnBoot();

async function shutdown(signal: string) {
  logger.info({ signal }, 'shutting down');
  // Stop taking new requests and let the ones in flight finish (10 s at most), so no save is cut off halfway.
  await new Promise<void>((resolve) => {
    const giveUp = setTimeout(resolve, 10_000);
    server.close(() => { clearTimeout(giveUp); resolve(); });
    server.closeIdleConnections();
  });
  await Promise.allSettled([prisma.$disconnect(), redis?.quit(), closeSentry()]);
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));
