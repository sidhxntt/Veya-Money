import { config, isProd } from '../config.js';
import { prisma } from '../lib/db.js';
import { badRequest, tooMany, unavailable } from '../lib/errors.js';
import { hashCode, newCode, OTP_MAX_ATTEMPTS, OTP_TTL_MS, sameHash, sendCode } from '../lib/otp.js';

/** Sends a 6-digit code to a phone (5 an hour at most). Used for sign-in and for adding a number. */
export async function requestOtp(phone: string) {
  // The app signs in with Apple or Google. Live, codes would only be printed to the log, so don't send any
  // (and don't let anyone run up this table) until an SMS provider is set.
  if (isProd && config.OTP_PROVIDER === 'console') throw unavailable('Sign-in by text message is not available');
  const recent = await prisma.otpCode.count({ where: { phone, createdAt: { gt: new Date(Date.now() - 3600_000) } } });
  if (recent >= 5) throw tooMany('Too many codes sent to this number. Try again in an hour.');
  const code = newCode();
  await prisma.otpCode.create({ data: { phone, codeHash: hashCode(phone, code), expiresAt: new Date(Date.now() + OTP_TTL_MS) } });
  await sendCode(phone, code);
  return { sent: true, phone, expiresIn: OTP_TTL_MS / 1000 };
}

/** Checks the latest live code for a phone and uses it up. Throws a message to show if it's wrong. */
export async function checkOtp(phone: string, code: string) {
  const otp = await prisma.otpCode.findFirst({
    where: { phone, usedAt: null, expiresAt: { gt: new Date() } },
    orderBy: { createdAt: 'desc' },
  });
  if (!otp) throw badRequest('That code has expired. Ask for a new one.');
  if (otp.attempts >= OTP_MAX_ATTEMPTS) throw tooMany('Too many wrong tries. Ask for a new code.');
  const devPass = !isProd && config.OTP_DEV_CODE !== undefined && code === config.OTP_DEV_CODE;
  if (!devPass && !sameHash(otp.codeHash, hashCode(phone, code))) {
    await prisma.otpCode.update({ where: { id: otp.id }, data: { attempts: { increment: 1 } } });
    throw badRequest("That code isn't right");
  }
  await prisma.otpCode.update({ where: { id: otp.id }, data: { usedAt: new Date() } });
}
