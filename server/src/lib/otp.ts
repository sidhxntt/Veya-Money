import { createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { config } from '../config.js';
import { logger } from './logger.js';
import { unavailable } from './errors.js';

export const OTP_TTL_MS = 5 * 60 * 1000;
export const OTP_MAX_ATTEMPTS = 5;

export const newCode = () => String(randomInt(0, 1_000_000)).padStart(6, '0');

export const hashCode = (phone: string, code: string) =>
  createHmac('sha256', config.JWT_SECRET).update(`${phone}:${code}`).digest('hex');

export function sameHash(a: string, b: string): boolean {
  const x = Buffer.from(a, 'hex'); const y = Buffer.from(b, 'hex');
  return x.length === y.length && timingSafeEqual(x, y);
}

/**
 * Sends the code by SMS (MSG91), or prints it to the log for local dev.
 * TODO(sms): needs MSG91 keys and a DLT-approved OTP template (TRAI rule for business SMS in India).
 */
export async function sendCode(phone: string, code: string): Promise<void> {
  if (config.OTP_PROVIDER === 'console') {
    logger.info({ phone }, `Sign-in code for ${phone}: ${code}`);
    return;
  }
  if (!config.MSG91_AUTH_KEY || !config.MSG91_TEMPLATE_ID) throw unavailable('SMS is not set up');
  const url = new URL('https://control.msg91.com/api/v5/otp');
  url.searchParams.set('template_id', config.MSG91_TEMPLATE_ID);
  url.searchParams.set('mobile', phone.replace('+', ''));
  url.searchParams.set('otp', code);
  const res = await fetch(url, { method: 'POST', headers: { authkey: config.MSG91_AUTH_KEY } });
  if (!res.ok) {
    logger.error({ status: res.status }, 'MSG91 send failed');
    throw unavailable("Couldn't send the code, try again");
  }
}
