import { randomBytes } from 'node:crypto';
import { Router } from 'express';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { invitePage } from '../lib/invitePage.js';
import { invitePageLimiter } from '../middleware/rateLimit.js';

/**
 * Public pages for https invite links. Served from APP_LINK_DOMAIN, so iOS opens the app straight to
 * the invite when it's installed, and anyone else sees a page with the group's name, in the app's own look
 * (`lib/invitePage.ts`).
 */
export const linksRouter = Router();

/** The https link for an invite, or null until APP_LINK_DOMAIN is set. */
export const inviteUrl = (code: string) => (config.APP_LINK_DOMAIN ? `https://${config.APP_LINK_DOMAIN}/invite/${code}` : null);

/** Tells iOS which paths on this domain belong to the app (Universal Links). */
linksRouter.get('/.well-known/apple-app-site-association', (_req, res) => {
  if (!config.APPLE_TEAM_ID) return res.status(404).json({ error: { code: 'not_found', message: 'APPLE_TEAM_ID is not set' } });
  res.type('application/json').send(JSON.stringify({
    applinks: {
      details: [{
        appIDs: [`${config.APPLE_TEAM_ID}.${config.APPLE_BUNDLE_ID}`],
        components: [{ '/': '/invite/*', comment: 'Group invites' }],
      }],
    },
  }));
});

/** What someone without the app sees when they open an invite link. */
linksRouter.get('/invite/:code', invitePageLimiter, async (req, res) => {
  const code = String(req.params.code).toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 12);
  const invite = await prisma.invite.findUnique({ where: { code }, include: { group: { select: { name: true, deleted: true, colorIndex: true } } } });
  // A personal invite is spent once the person it was for has joined.
  const spent = invite?.memberId
    ? (await prisma.groupMember.findFirst({ where: { id: invite.memberId, leftAt: null }, select: { userId: true } }))?.userId != null
    : false;
  const live = invite && !invite.group.deleted && invite.expiresAt > new Date() && !spent;
  // Who's in already, for the cover: how many, and each one's avatar. No names leave here.
  const members = live && invite ? await prisma.groupMember.findMany({
    where: { groupId: invite.groupId, userId: { not: null }, leftAt: null, role: { notIn: ['guest', 'kitty', 'deleted'] } },
    orderBy: { createdAt: 'asc' },
    select: { extra: true, user: { select: { gender: true } } },
  }) : [];
  const joined = members.map((m) => {
    const picked = (m.extra as { gender?: unknown } | null)?.gender;
    return typeof picked === 'string' && picked !== 'unspecified' ? picked : m.user?.gender ?? 'unspecified';
  });
  // The page carries its own styles and one script (its moving ground): allowed by nonce, and nothing else is.
  const nonce = randomBytes(16).toString('base64');
  res.set('Content-Security-Policy',
    `default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`);
  res.type('html').set('cache-control', 'no-store').send(invitePage({
    live: Boolean(live), code, nonce, joined, groupName: invite?.group.name, colorIndex: invite?.group.colorIndex,
    // TODO(app-store): set APP_STORE_URL and APP_STORE_ID once the app is listed.
    storeUrl: config.APP_STORE_URL, storeId: config.APP_STORE_ID, pageUrl: inviteUrl(code),
  }));
});
