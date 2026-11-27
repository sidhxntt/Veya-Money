import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/db.js';
import { badRequest } from '../lib/errors.js';
import { body, query } from '../lib/validate.js';
import { me } from '../middleware/auth.js';
import { ENTITIES, entityNames, type Entity } from '../services/records.js';

export const syncRouter = Router();

/**
 * Pull: everything that changed after `since` (a cursor from the last pull, 0 for a full copy),
 * oldest first. Keep pulling while `hasMore`.
 */
syncRouter.get('/pull', async (req, res) => {
  const { since, limit } = query(req, z.object({
    since: z.coerce.number().int().min(0).default(0),
    limit: z.coerce.number().int().min(1).max(1000).default(500),
  }));
  const rows = await prisma.record.findMany({
    where: { userId: me(req), seq: { gt: BigInt(since) } },
    orderBy: { seq: 'asc' },
    take: limit + 1,
  });
  const page = rows.slice(0, limit);
  res.json({
    changes: page.map((r) => ({
      entity: r.entity, id: r.id, data: r.data, deleted: r.deleted, version: r.version, updatedAt: r.updatedAt,
    })),
    cursor: page.length ? Number(page[page.length - 1]!.seq) : since,
    hasMore: rows.length > limit,
  });
});

const change = z.object({
  entity: z.enum(entityNames as [Entity, ...Entity[]]),
  id: z.string().min(1).max(100),
  op: z.enum(['upsert', 'delete']),
  data: z.record(z.unknown()).optional(),
  /** The version the phone last saw. If the server has moved on, you get a conflict instead. */
  baseVersion: z.number().int().min(1).optional(),
});

/**
 * Push: up to 500 changes, applied in order in one transaction. Without baseVersion the last write
 * wins; with it, a change made elsewhere comes back as a conflict holding the server's copy.
 */
syncRouter.post('/push', async (req, res) => {
  const { changes } = body(req, z.object({ changes: z.array(change).min(1).max(500) }));
  const userId = me(req);

  // Check every payload before writing anything.
  changes.forEach((c, i) => {
    if (c.op === 'delete') return;
    if (!c.data) throw badRequest(`changes[${i}]: data is required for upsert`);
    const ok = ENTITIES[c.entity].safeParse(c.data);
    if (!ok.success) throw badRequest(`changes[${i}] (${c.entity}) is not valid`, ok.error.flatten());
  });

  const applied: { entity: string; id: string; version: number }[] = [];
  const conflicts: { entity: string; id: string; server: unknown }[] = [];

  await prisma.$transaction(async (tx) => {
    for (const c of changes) {
      if (c.baseVersion !== undefined) {
        const current = await tx.record.findUnique({ where: { userId_entity_id: { userId, entity: c.entity, id: c.id } } });
        if (current && current.version !== c.baseVersion) {
          conflicts.push({ entity: c.entity, id: c.id, server: { data: current.data, deleted: current.deleted, version: current.version } });
          continue;
        }
      }
      const deleted = c.op === 'delete';
      const data = JSON.stringify(deleted ? {} : c.data);
      const [row] = await tx.$queryRaw<{ version: number }[]>`
        INSERT INTO records (user_id, entity, id, data, deleted)
        VALUES (${userId}::uuid, ${c.entity}, ${c.id}, ${data}::jsonb, ${deleted})
        ON CONFLICT (user_id, entity, id) DO UPDATE SET
          data = CASE WHEN EXCLUDED.deleted THEN records.data ELSE EXCLUDED.data END,
          deleted = EXCLUDED.deleted,
          version = records.version + 1,
          seq = nextval('records_seq'),
          updated_at = now()
        RETURNING version`;
      applied.push({ entity: c.entity, id: c.id, version: row!.version });
    }
  });

  res.json({ applied, conflicts });
});
