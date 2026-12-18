import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { billsChanged } from '../lib/queue.js';
import { body, MAX_PAISE, query } from '../lib/validate.js';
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
  data: z.record(z.string(), z.unknown()).optional(),
  /** The version the phone last saw. If the server has moved on, you get a conflict instead. */
  baseVersion: z.number().int().min(1).optional(),
});

/** Why a record's data was turned down, in a few words the app can show ("total: an amount above ₹10 crore"). */
function reasonFor(error: z.ZodError): string {
  const issue = error.issues[0];
  if (!issue) return 'not valid';
  const field = issue.path.join('.') || 'data';
  if (issue.code === 'too_big' && typeof issue.maximum !== 'undefined' && Number(issue.maximum) === MAX_PAISE) {
    return `${field}: an amount above ₹10 crore`;
  }
  return `${field}: ${issue.message}`;
}

/**
 * Push: up to 500 changes, applied in order in one transaction. Without baseVersion the last write
 * wins; with it, a change made elsewhere comes back as a conflict holding the server's copy.
 * A record whose data isn't valid is skipped and listed in `rejected` with the reason; the rest are
 * applied (one bad payment mustn't throw away every other change sent with it).
 */
syncRouter.post('/push', async (req, res) => {
  const { changes: sent } = body(req, z.object({ changes: z.array(change).min(1).max(500) }));
  const userId = me(req);

  // Check every payload before writing anything.
  const rejected: { entity: string; id: string; reason: string }[] = [];
  const changes = sent.filter((c) => {
    if (c.op === 'delete') return true;
    if (!c.data) {
      rejected.push({ entity: c.entity, id: c.id, reason: 'data is required for upsert' });
      return false;
    }
    const ok = ENTITIES[c.entity].safeParse(c.data);
    if (!ok.success) rejected.push({ entity: c.entity, id: c.id, reason: reasonFor(ok.error) });
    return ok.success;
  });

  const key = (c: { entity: string; id: string }) => `${c.entity}/${c.id}`;
  const conflicts: { entity: string; id: string; server: unknown }[] = [];
  const versions = new Map<string, number>();
  let toApply: typeof changes = [];

  // One read for the versions it checks, one write for the whole batch (not a round trip per change).
  if (changes.length > 0) await prisma.$transaction(async (tx) => {
    // One push per account at a time. Two phones saving at once would otherwise both pass the version check
    // below and the later one would overwrite silently; and a push that commits late would land behind a
    // cursor another phone has already pulled past, so that phone would never see it.
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${userId}, 0))`;
    const checked = changes.filter((c) => c.baseVersion !== undefined);
    const current = checked.length === 0 ? [] : await tx.$queryRaw<{ entity: string; id: string; data: unknown; deleted: boolean; version: number }[]>`
      SELECT r.entity, r.id, r.data, r.deleted, r.version FROM records r
      JOIN unnest(${checked.map((c) => c.entity)}::text[], ${checked.map((c) => c.id)}::text[]) AS k(entity, id)
        ON r.entity = k.entity AND r.id = k.id
      WHERE r.user_id = ${userId}::uuid`;
    const onServer = new Map(current.map((r) => [key(r), r]));
    toApply = changes.filter((c) => {
      const server = c.baseVersion === undefined ? undefined : onServer.get(key(c));
      if (server && server.version !== c.baseVersion) {
        conflicts.push({ entity: c.entity, id: c.id, server: { data: server.data, deleted: server.deleted, version: server.version } });
        return false;
      }
      return true;
    });
    if (toApply.length === 0) return;

    // The same record twice in one push: the later change wins (one row can only change once per statement).
    const latest = [...new Map(toApply.map((c) => [key(c), c])).values()];
    const rows = await tx.$queryRaw<{ entity: string; id: string; version: number }[]>`
      INSERT INTO records (user_id, entity, id, data, deleted)
      SELECT ${userId}::uuid, k.entity, k.id, k.data::jsonb, k.deleted
      FROM unnest(
        ${latest.map((c) => c.entity)}::text[], ${latest.map((c) => c.id)}::text[],
        ${latest.map((c) => JSON.stringify(c.op === 'delete' ? {} : c.data))}::text[], ${latest.map((c) => c.op === 'delete')}::boolean[]
      ) AS k(entity, id, data, deleted)
      ON CONFLICT (user_id, entity, id) DO UPDATE SET
        data = CASE
          WHEN EXCLUDED.deleted THEN records.data
          -- An app version from before term cover saves the picture without the key: keep the answer it didn't know.
          -- Newer versions always send it (null when cleared).
          WHEN EXCLUDED.entity = 'picture' AND NOT (EXCLUDED.data ? 'termCover') AND (records.data ? 'termCover')
            THEN EXCLUDED.data || jsonb_build_object('termCover', records.data -> 'termCover')
          ELSE EXCLUDED.data END,
        deleted = EXCLUDED.deleted,
        version = records.version + 1,
        seq = nextval('records_seq'),
        updated_at = now()
      RETURNING entity, id, version`;
    for (const row of rows) versions.set(key(row), row.version);
  });

  const applied = toApply.map((c) => ({ entity: c.entity, id: c.id, version: versions.get(key(c))! }));
  // A bill or EMI changed (paid, ticked off by a bank SMS, edited): the account's other phones fetch it and move
  // their own reminders, so none of them reminds about a bill that's paid (RP5). Never fails the save.
  if (applied.some((c) => c.entity === 'bill' || c.entity === 'emi')) {
    await billsChanged(userId).catch((err) => logger.warn({ err }, 'bills-changed push not queued'));
  }
  res.json({ applied, conflicts, rejected });
});
