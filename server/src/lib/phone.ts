import { badRequest } from './errors.js';

/** "98765 43210", "+91-98765-43210", "09876543210" → "+919876543210". Indian mobiles only for now. */
export function normalisePhone(input: string): string {
  const digits = input.replace(/[^\d+]/g, '');
  let local = digits;
  if (local.startsWith('+91')) local = local.slice(3);
  else if (local.startsWith('91') && local.length === 12) local = local.slice(2);
  else if (local.startsWith('0') && local.length === 11) local = local.slice(1);
  if (!/^[6-9]\d{9}$/.test(local)) throw badRequest('Enter a 10-digit Indian mobile number');
  return `+91${local}`;
}
