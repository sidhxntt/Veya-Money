import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import pg from 'pg';

/**
 * Rebuilds the test database from prisma/migrations before the run: the same SQL `prisma migrate
 * deploy` applies, so the tests see exactly the production schema.
 */
export default async function setup() {
  const url = process.env.DATABASE_URL ?? 'postgres://veyamoney:veyamoney@localhost:5432/veyamoney_test';
  if (!/_test\b/.test(url)) throw new Error(`Refusing to wipe ${url}: tests need a *_test database`);
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  await client.query('DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;');
  const dir = join(import.meta.dirname, '..', 'prisma', 'migrations');
  for (const m of readdirSync(dir).filter((d) => /^\d/.test(d)).sort()) {
    await client.query(readFileSync(join(dir, m, 'migration.sql'), 'utf8'));
  }
  await client.end();
}
