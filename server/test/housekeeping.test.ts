import { ListObjectsV2Command, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { describe, expect, it } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { sha256 } from '../src/lib/tokens.js';
import { runCleanup } from '../src/worker/cleanup.js';
import { api, newPhone, signIn, uuid } from './helpers.js';

type Session = Awaited<ReturnType<typeof signIn>>;
const DAY = 24 * 3600_000;
const ago = (days: number) => new Date(Date.now() - days * DAY);

/** A group made by `owner`, with the others joined through an invite. Returns everyone's member ids. */
async function groupWith(owner: Session, ...others: Session[]) {
  const id = uuid();
  const ownerMember = uuid();
  await api().post('/v1/groups').set(owner.auth).send({ id, myMemberId: ownerMember, name: 'Flat' }).expect(201);
  const inv = await api().post(`/v1/groups/${id}/invites`).set(owner.auth).expect(201);
  const members: string[] = [];
  for (const o of others) {
    const res = await api().post(`/v1/invites/${inv.body.code}/accept`).set(o.auth).send({}).expect(201);
    members.push(res.body.memberId);
  }
  return { id, ownerMember, members, code: inv.body.code as string };
}

const roles = async (groupId: string, as: Session) => {
  const { body } = await api().get(`/v1/groups/${groupId}`).set(as.auth).expect(200);
  return Object.fromEntries(body.members.map((m: { id: string; role: string }) => [m.id, m.role]));
};

describe('daily cleanup', () => {
  it('clears expired codes, old idempotency replies, expired sessions and long-expired invites, and keeps live ones', async () => {
    const s = await signIn();
    const phone = `+91${newPhone()}`;
    const oldCode = await prisma.otpCode.create({ data: { phone, codeHash: 'x', expiresAt: ago(2) } });
    const liveCode = await prisma.otpCode.create({ data: { phone, codeHash: 'y', expiresAt: new Date(Date.now() + 60_000) } });
    await prisma.idempotencyKey.create({ data: { userId: s.userId, key: 'old', method: 'POST', path: '/x', status: 200, body: {}, createdAt: ago(2) } });
    await prisma.idempotencyKey.create({ data: { userId: s.userId, key: 'new', method: 'POST', path: '/x', status: 200, body: {} } });
    const expired = await prisma.session.create({ data: { userId: s.userId, refreshHash: sha256(uuid()), expiresAt: ago(1) } });
    const g = await groupWith(s);
    await prisma.invite.create({ data: { code: 'OLDCODE1', groupId: g.id, expiresAt: ago(8) } });
    await prisma.invite.create({ data: { code: 'RECENT01', groupId: g.id, expiresAt: ago(2) } });

    const removed = await runCleanup();
    expect(removed.otpCodes).toBeGreaterThanOrEqual(1);

    expect(await prisma.otpCode.findUnique({ where: { id: oldCode.id } })).toBeNull();
    expect(await prisma.otpCode.findUnique({ where: { id: liveCode.id } })).not.toBeNull();
    expect((await prisma.idempotencyKey.findMany({ where: { userId: s.userId } })).map((k) => k.key)).toEqual(['new']);
    expect(await prisma.session.findUnique({ where: { id: expired.id } })).toBeNull();
    // Your own session is still good.
    await api().get('/v1/me').set(s.auth).expect(200);
    expect(await prisma.invite.findUnique({ where: { code: 'OLDCODE1' } })).toBeNull();
    expect(await prisma.invite.findUnique({ where: { code: 'RECENT01' } })).not.toBeNull();
    expect(await prisma.invite.findUnique({ where: { code: g.code } })).not.toBeNull();
  });
});

describe('deleting an account', () => {
  it('removes their receipt photos from storage', async () => {
    const s = await signIn();
    const storage = new S3Client({
      region: config.S3_REGION, endpoint: config.S3_ENDPOINT, forcePathStyle: true,
      credentials: { accessKeyId: config.S3_ACCESS_KEY!, secretAccessKey: config.S3_SECRET_KEY! },
    });
    const other = await signIn();
    const mine = `receipts/${s.userId}/${uuid()}.jpg`;
    const theirs = `receipts/${other.userId}/${uuid()}.jpg`;
    for (const Key of [mine, theirs]) {
      await storage.send(new PutObjectCommand({ Bucket: config.S3_BUCKET, Key, Body: 'jpeg', ContentType: 'image/jpeg' }));
    }
    const list = async (userId: string) =>
      (await storage.send(new ListObjectsV2Command({ Bucket: config.S3_BUCKET, Prefix: `receipts/${userId}/` }))).KeyCount ?? 0;
    expect(await list(s.userId)).toBe(1);

    await api().delete('/v1/me').set(s.auth).expect(200);
    expect(await list(s.userId)).toBe(0);
    expect(await list(other.userId)).toBe(1);
  });

  it('marks their group rows as deleted, so nobody can join as them, and passes ownership on', async () => {
    const owner = await signIn(undefined, 'Kabir');
    const friend = await signIn(undefined, 'Zoya');
    const g = await groupWith(owner, friend);

    await api().delete('/v1/me').set(owner.auth).expect(200);
    expect(await roles(g.id, friend)).toEqual({ [g.ownerMember]: 'deleted', [g.members[0]!]: 'owner' });

    const newcomer = await signIn();
    const inv = await api().post(`/v1/groups/${g.id}/invites`).set(friend.auth).expect(201);
    const preview = await api().get(`/v1/invites/${inv.body.code}`).set(newcomer.auth).expect(200);
    expect(preview.body.members.map((m: { id: string }) => m.id)).not.toContain(g.ownerMember);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(newcomer.auth).send({ memberId: g.ownerMember }).expect(404);
    // The new owner can delete the group.
    await api().delete(`/v1/groups/${g.id}`).set(friend.auth).expect(200);
  });
});

describe('group ownership and members', () => {
  it('only the owner can remove themselves; when they leave, the longest-standing member takes over', async () => {
    const owner = await signIn();
    const first = await signIn();
    const second = await signIn();
    const g = await groupWith(owner, first, second);

    await api().delete(`/v1/groups/${g.id}/members/${g.ownerMember}`).set(first.auth).expect(403);
    await api().post(`/v1/groups/${g.id}/leave`).set(owner.auth).expect(200);
    const r = await roles(g.id, first);
    expect(r[g.members[0]!]).toBe('owner');
    expect(r[g.members[1]!]).toBe('member');
    await api().delete(`/v1/groups/${g.id}`).set(second.auth).expect(403);
    await api().delete(`/v1/groups/${g.id}`).set(first.auth).expect(200);
  });

  it('keeps the kitty out of invites, and a claimed guest becomes a member', async () => {
    const owner = await signIn();
    const id = uuid();
    const kitty = uuid();
    const guest = uuid();
    await api().post('/v1/groups').set(owner.auth).send({
      id, myMemberId: uuid(), name: 'Trip', hasKitty: true,
      members: [{ id: kitty, name: 'Kitty', role: 'kitty' }, { id: guest, name: 'Neha', role: 'guest' }],
    }).expect(201);
    const inv = await api().post(`/v1/groups/${id}/invites`).set(owner.auth).expect(201);
    const neha = await signIn();
    const preview = await api().get(`/v1/invites/${inv.body.code}`).set(neha.auth).expect(200);
    expect(preview.body.members.map((m: { id: string }) => m.id)).not.toContain(kitty);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(neha.auth).send({ memberId: kitty }).expect(404);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(neha.auth).send({ memberId: guest }).expect(201);
    expect((await roles(id, owner))[guest]).toBe('member');
  });

  it("can still edit an old expense with someone who has left, but can't settle with them", async () => {
    const owner = await signIn();
    const id = uuid();
    const me = uuid();
    const rahul = uuid();
    await api().post('/v1/groups').set(owner.auth).send({ id, myMemberId: me, name: 'Lunch', members: [{ id: rahul, name: 'Rahul' }] }).expect(201);
    const e = uuid();
    const lunch = (amount: number) => ({
      title: 'Lunch', amount, spentOn: '2026-11-10',
      payers: [{ memberId: rahul, amount }], splits: [{ memberId: rahul, amount }],
    });
    await api().post(`/v1/groups/${id}/expenses`).set(owner.auth).send({ id: e, ...lunch(50_000) }).expect(201);
    await api().delete(`/v1/groups/${id}/members/${rahul}`).set(owner.auth).expect(200);

    await api().patch(`/v1/groups/${id}/expenses/${e}`).set(owner.auth).send(lunch(60_000)).expect(200);
    await api().post(`/v1/groups/${id}/expenses`).set(owner.auth).send({ id: uuid(), ...lunch(10_000) }).expect(400);
    await api().post(`/v1/groups/${id}/settlements`).set(owner.auth)
      .send({ id: uuid(), fromMember: me, toMember: rahul, amount: 100 }).expect(400);
  });

  it('a settlement id from another group is a conflict, not a leak', async () => {
    const a = await signIn();
    const b = await signIn();
    const ga = { id: uuid(), me: uuid(), other: uuid() };
    const gb = { id: uuid(), me: uuid(), other: uuid() };
    await api().post('/v1/groups').set(a.auth).send({ id: ga.id, myMemberId: ga.me, name: 'A', members: [{ id: ga.other, name: 'X' }] }).expect(201);
    await api().post('/v1/groups').set(b.auth).send({ id: gb.id, myMemberId: gb.me, name: 'B', members: [{ id: gb.other, name: 'Y' }] }).expect(201);
    const sid = uuid();
    await api().post(`/v1/groups/${ga.id}/settlements`).set(a.auth).send({ id: sid, fromMember: ga.other, toMember: ga.me, amount: 500 }).expect(201);
    await api().post(`/v1/groups/${gb.id}/settlements`).set(b.auth).send({ id: sid, fromMember: gb.other, toMember: gb.me, amount: 500 }).expect(409);
  });
});
