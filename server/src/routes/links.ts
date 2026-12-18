import { Router } from 'express';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';

/**
 * Public pages for https invite links. Served from APP_LINK_DOMAIN, so iOS opens the app straight to
 * the invite when it's installed, and anyone else sees a small page with the group's name.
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

const escape = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** What someone without the app sees when they open an invite link. */
linksRouter.get('/invite/:code', async (req, res) => {
  const code = String(req.params.code).toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 12);
  const invite = await prisma.invite.findUnique({ where: { code }, include: { group: { select: { name: true, deleted: true } } } });
  // A personal invite is spent once the person it was for has joined.
  const spent = invite?.memberId
    ? (await prisma.groupMember.findFirst({ where: { id: invite.memberId, leftAt: null }, select: { userId: true } }))?.userId != null
    : false;
  const live = invite && !invite.group.deleted && invite.expiresAt > new Date() && !spent;
  const title = live ? `Join ${invite.group.name} on Veya Money` : 'This invite has expired';
  const body = live
    ? `You've been invited to split expenses in <b>${escape(invite.group.name)}</b>.`
    : 'Ask whoever sent it for a new link.';
  // TODO(app-store): set APP_STORE_URL once the app is listed.
  const store = config.APP_STORE_URL ? `<a class="btn ghost" href="${escape(config.APP_STORE_URL)}">Get the app</a>` : '';
  res.type('html').set('cache-control', 'no-store').send(`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escape(title)}</title>
<style>
  body{margin:0;min-height:100vh;display:grid;place-items:center;background:#F5F3EE;font:16px/1.5 -apple-system,system-ui,sans-serif;color:#15171A}
  .card{max-width:340px;margin:24px;padding:28px;background:#fff;border:2.5px solid #15171A;border-radius:28px;box-shadow:5px 5px 0 #15171A;text-align:center}
  h1{font-size:24px;line-height:1.2;margin:0 0 8px}
  p{margin:0 0 20px;color:#4B505A}
  .btn{display:block;margin-top:10px;padding:15px;border-radius:999px;background:#15171A;color:#fff;font-weight:600;text-decoration:none;border:2px solid #15171A}
  .ghost{background:#fff;color:#15171A}
  .note{margin:18px 0 0;font-size:13.5px}
  .chip{display:inline-block;margin-bottom:14px;padding:4px 12px;border-radius:999px;background:#C8F169;border:2px solid #15171A;font-weight:800;font-size:13px}
</style></head>
<body><div class="card"><span class="chip">Veya Money</span><h1>${escape(title)}</h1><p>${body}</p>
${live ? `<a class="btn" href="veyamoney://invite/${code}">Open in Veya Money</a>${store}
<p class="note">New here? Get the app and sign in first, then open this link again to join. Or enter the code <b>${escape(code)}</b> in the app.</p>` : ''}
</div></body></html>`);
});
