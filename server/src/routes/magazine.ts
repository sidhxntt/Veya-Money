import { Router } from 'express';
import { config } from '../config.js';
import { latestIssue } from '../services/magazine.js';

export const magazineRouter = Router();

/**
 * The newest issue of the weekly money magazine, the same for everyone. Only reads: the worker writes issues on its
 * schedule. `status`: "ready" (`issue` is this week's, or last week's until then), "none" (nothing written yet) or "off".
 */
magazineRouter.get('/', async (_req, res) => {
  if (!config.FEATURE_MAGAZINE) return void res.json({ status: 'off', issue: null });
  const issue = await latestIssue();
  res.json({ status: issue ? 'ready' : 'none', issue });
});
