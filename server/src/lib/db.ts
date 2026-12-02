import { PrismaPg } from '@prisma/adapter-pg';
import pg from 'pg';
import { PrismaClient } from '../generated/prisma/client.js';
import { config } from '../config.js';

/** The process's Postgres connections (kept here so /metrics can report how busy they are). */
export const pool = new pg.Pool({ connectionString: config.DATABASE_URL, max: config.DB_POOL_SIZE });

/** One Prisma client for the process. Prisma 7 talks to Postgres through `pg`, no engine binary. */
export const prisma = new PrismaClient({ adapter: new PrismaPg(pool) });

export type Tx = Parameters<Parameters<typeof prisma.$transaction>[0]>[0];
