import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../generated/prisma/client.js';
import { config } from '../config.js';

/** One Prisma client for the process. Prisma 7 talks to Postgres through `pg`, no engine binary. */
export const prisma = new PrismaClient({ adapter: new PrismaPg({ connectionString: config.DATABASE_URL, max: config.DB_POOL_SIZE }) });

export type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];
