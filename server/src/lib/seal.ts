import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { config } from '../config.js';

/**
 * Encrypts small secrets we must keep (like Apple's refresh token). AC7: they're sealed with `SEAL_KEY`, a key of
 * their own, so rotating JWT_SECRET doesn't make Apple's token unreadable (deleting the account must still revoke
 * Sign in with Apple). Without SEAL_KEY, and for anything sealed before it was set, the key comes from JWT_SECRET.
 */
const derived = (secret: string) => createHash('sha256').update(`${secret}:seal`).digest();
const keys = () => {
  const legacy = derived(config.JWT_SECRET);
  return config.SEAL_KEY ? [derived(config.SEAL_KEY), legacy] : [legacy];
};

export function seal(plain: string): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', keys()[0]!, iv);
  const data = Buffer.concat([cipher.update(plain, 'utf8'), cipher.final()]);
  return [iv, cipher.getAuthTag(), data].map((b) => b.toString('base64url')).join('.');
}

/** Tries `SEAL_KEY` first, then the JWT_SECRET key it replaced. Null when neither opens it. */
export function unseal(sealed: string): string | null {
  for (const key of keys()) {
    try {
      const [iv, tag, data] = sealed.split('.').map((p) => Buffer.from(p, 'base64url'));
      const decipher = createDecipheriv('aes-256-gcm', key, iv!);
      decipher.setAuthTag(tag!);
      return Buffer.concat([decipher.update(data!), decipher.final()]).toString('utf8');
    } catch {
      // the next key
    }
  }
  return null;
}
