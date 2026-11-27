/**
 * Local demo data: one account you can sign into from the simulator, with everything the app shows.
 * The data lives in prisma/seed-data.json; `npm run db:export` rewrites that file from the demo
 * account as it is now. The work is in src/lib/demoSeed.ts, which the API also runs on start in
 * development whenever the file has changed.
 *
 * Safe to run more than once: anything already there is left alone. Sign in with +91 98765 43210 and
 * the OTP_DEV_CODE (the app's sign-in buttons do this for you).
 *
 * With SEED_RESTORE=1 (`make seed`), the demo account is put back exactly as the file has it instead.
 */
import 'dotenv/config';
import { prisma } from '../src/lib/db.js';
import { seedDemo } from '../src/lib/demoSeed.js';

console.log(await seedDemo(process.env.SEED_RESTORE === '1'));
await prisma.$disconnect();
