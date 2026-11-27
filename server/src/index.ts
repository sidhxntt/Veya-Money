import { createApp } from './app.js';
import { config } from './config.js';
import { prisma } from './lib/db.js';
import { seedOnBoot } from './lib/demoSeed.js';
import { logger } from './lib/logger.js';
import { redis } from './lib/queue.js';

const server = createApp().listen(config.PORT, () => logger.info(`API on http://localhost:${config.PORT}`));

// Development: put the demo account back whenever prisma/seed-data.json changes (or the database was wiped).
void seedOnBoot();

async function shutdown(signal: string) {
  logger.info({ signal }, 'shutting down');
  server.close();
  await Promise.allSettled([prisma.$disconnect(), redis?.quit()]);
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));
