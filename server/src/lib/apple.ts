import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from 'jose';
import { config } from '../config.js';
import { badRequest, unauthorized } from './errors.js';
import { logger } from './logger.js';

const appleKeys = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));

export interface AppleIdentity {
  sub: string;
  email?: string;
  emailVerified: boolean;
}

/**
 * Checks a Sign in with Apple identity token. With `nonce` (the raw value the app generated), the
 * token must carry its SHA-256, so a token lifted from another sign-in can't be replayed.
 */
export async function verifyAppleToken(identityToken: string, nonce?: string): Promise<AppleIdentity> {
  if (config.APPLE_REQUIRE_NONCE && !nonce) throw badRequest('Missing sign-in nonce');
  let payload;
  try {
    ({ payload } = await jwtVerify(identityToken, appleKeys, {
      issuer: 'https://appleid.apple.com',
      audience: config.APPLE_BUNDLE_ID,
    }));
  } catch {
    throw unauthorized('Apple sign-in could not be verified');
  }
  if (nonce && payload.nonce !== createHash('sha256').update(nonce).digest('hex')) {
    throw unauthorized('Apple sign-in could not be verified');
  }
  return {
    sub: String(payload.sub),
    email: typeof payload.email === 'string' ? payload.email : undefined,
    emailVerified: payload.email_verified === true || payload.email_verified === 'true',
  };
}

function signInKey(): string | null {
  if (config.APPLE_SIGNIN_KEY) return config.APPLE_SIGNIN_KEY.replace(/\\n/g, '\n');
  if (config.APPLE_SIGNIN_KEY_PATH) return readFileSync(config.APPLE_SIGNIN_KEY_PATH, 'utf8');
  return null;
}

/** True once the team id and a Sign in with Apple key are set. */
export const appleServerReady = () => Boolean(config.APPLE_TEAM_ID && config.APPLE_SIGNIN_KEY_ID && signInKey());

/** The short-lived client secret Apple's token endpoints want: a JWT signed with your Sign in with Apple key. */
async function clientSecret(): Promise<string> {
  const key = await importPKCS8(signInKey()!, 'ES256');
  return new SignJWT({})
    .setProtectedHeader({ alg: 'ES256', kid: config.APPLE_SIGNIN_KEY_ID! })
    .setIssuer(config.APPLE_TEAM_ID!)
    .setSubject(config.APPLE_BUNDLE_ID)
    .setAudience('https://appleid.apple.com')
    .setIssuedAt()
    .setExpirationTime('5m')
    .sign(key);
}

async function appleForm(path: string, fields: Record<string, string>) {
  return fetch(`https://appleid.apple.com${path}`, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ client_id: config.APPLE_BUNDLE_ID, client_secret: await clientSecret(), ...fields }),
    signal: AbortSignal.timeout(10_000),
  });
}

/**
 * Swaps the one-time authorization code from the app for Apple's refresh token, which we keep only to
 * revoke it if the account is deleted (App Store rule 5.1.1(v)). Returns null if not set up yet.
 */
export async function exchangeAppleCode(code: string): Promise<string | null> {
  if (!appleServerReady()) return null;
  const res = await appleForm('/auth/token', { code, grant_type: 'authorization_code' });
  if (!res.ok) {
    logger.warn({ status: res.status }, 'apple code exchange failed');
    return null;
  }
  const data = (await res.json()) as { refresh_token?: string };
  return data.refresh_token ?? null;
}

/** Tells Apple to forget this app's sign-in for the user. Best effort: failures are logged. */
export async function revokeAppleToken(refreshToken: string): Promise<boolean> {
  if (!appleServerReady()) return false;
  const res = await appleForm('/auth/revoke', { token: refreshToken, token_type_hint: 'refresh_token' }).catch(() => null);
  if (!res?.ok) logger.warn({ status: res?.status }, 'apple revoke failed');
  return Boolean(res?.ok);
}
