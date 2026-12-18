import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { body } from '../lib/validate.js';

export const upiRouter = Router();

/**
 * name@handle: 2+ of letters, digits, dot, dash or underscore, then a bank handle that starts with a letter
 * and may carry digits, dots or dashes after it (handles aren't letters only).
 */
export const UPI_PATTERN = /^[\w.\-]{2,256}@[a-zA-Z][a-zA-Z0-9.\-]{1,63}$/;

/**
 * Checks a UPI ID before it's saved. Today only the format is checked: `verified` stays false and
 * there's no account name, so the app should say "looks right" rather than "verified".
 */
upiRouter.post('/verify', async (req, res) => {
  const { upi } = body(req, z.object({ upi: z.string().trim().max(300) }));
  const valid = UPI_PATTERN.test(upi);
  // TODO(upi-provider): call a VPA validation API (e.g. Razorpay, Cashfree or Decentro) when
  // UPI_PROVIDER is set, and return the account holder's name so the app can show "✓ Aarav Kapoor".
  res.json({ upi, valid, verified: false, name: null, provider: config.UPI_PROVIDER, message: valid ? 'Looks like a valid UPI ID' : 'That doesn’t look like a UPI ID. It should be like name@bank' });
});
