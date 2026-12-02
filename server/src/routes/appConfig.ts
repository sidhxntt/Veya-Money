import { Router } from 'express';
import { config } from '../config.js';

export const appConfigRouter = Router();

/**
 * What the app checks at launch, before sign-in: the oldest version still allowed (older apps show
 * "Update Veya Money"), where to get the new one, and which features are switched on. Changing these is an
 * edit to the server's settings, not an App Store release.
 */
appConfigRouter.get('/config', (_req, res) => {
  res.set('cache-control', 'public, max-age=300').json({
    minimumVersion: config.MIN_APP_VERSION ?? null,
    appStoreUrl: config.APP_STORE_URL ?? null,
    features: { wren: config.FEATURE_WREN, invites: config.FEATURE_INVITES },
  });
});
