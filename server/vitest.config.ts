import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    globalSetup: ['./test/global-setup.ts'],
    // One shared test database, so files run one after another.
    fileParallelism: false,
    testTimeout: 20_000,
    hookTimeout: 30_000,
    env: {
      NODE_ENV: 'test',
      DATABASE_URL: process.env.DATABASE_URL ?? 'postgres://veyamoney:veyamoney@localhost:5432/veyamoney_test',
      JWT_SECRET: process.env.JWT_SECRET ?? 'test-secret-0123456789abcdef0123456789',
      OTP_DEV_CODE: '123456',
      REDIS_URL: '',
      // The local S3 stand-in from docker-compose (`storage` inside Docker, localhost outside it).
      S3_ACCESS_KEY: 'veyamoney',
      S3_SECRET_KEY: 'veyamoney-secret',
      S3_BUCKET: 'veyamoney-receipts',
      S3_ENDPOINT: process.env.S3_ENDPOINT ?? 'http://localhost:9000',
      S3_PUBLIC_ENDPOINT: 'http://localhost:9000',
    },
  },
});
