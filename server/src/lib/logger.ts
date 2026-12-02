import { pino } from 'pino';
import { config, isProd, isTest } from '../config.js';

export const logger = pino({
  level: isTest ? 'silent' : config.LOG_LEVEL,
  redact: [
    'req.headers.authorization', 'req.headers.cookie', '*.refreshToken', '*.accessToken', '*.code', '*.identityToken',
    '*.idToken', '*.authorizationCode', '*.nonce', '*.deviceToken', '*.token',
  ],
  ...(isProd || !config.LOG_PRETTY ? {} : { transport: { target: 'pino-pretty', options: { colorize: true, translateTime: 'HH:MM:ss' } } }),
});
