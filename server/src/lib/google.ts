import { createRemoteJWKSet, jwtVerify } from 'jose';
import { config } from '../config.js';
import { unauthorized, unavailable } from './errors.js';

const googleKeys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'));

export const googleClientIds = () => (config.GOOGLE_CLIENT_IDS ?? '').split(',').map((s) => s.trim()).filter(Boolean);

/**
 * Checks a Google Sign-In ID token from the app and returns Google's stable user id. With `nonce` (the
 * value the app put in its sign-in request), the token must carry the same one, so it can't be replayed.
 */
export async function verifyGoogleToken(idToken: string, nonce?: string) {
  const audience = googleClientIds();
  if (audience.length === 0) throw unavailable('Google sign-in is not set up');
  try {
    const { payload } = await jwtVerify(idToken, googleKeys, {
      issuer: ['https://accounts.google.com', 'accounts.google.com'],
      audience,
    });
    if (nonce && payload.nonce !== nonce) throw new Error('nonce');
    return {
      sub: String(payload.sub),
      email: typeof payload.email === 'string' ? payload.email : undefined,
      emailVerified: payload.email_verified === true,
      name: typeof payload.name === 'string' ? payload.name : undefined,
    };
  } catch {
    throw unauthorized('Google sign-in could not be verified');
  }
}
