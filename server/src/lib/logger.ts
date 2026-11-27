import { pino } from 'pino';
import { config, isProd, isTest } from '../config.js';

export const logger = pino({
  level: isTest ? 'silent' : config.LOG_LEVEL,
  redact: ['req.headers.authorization', '*.refreshToken', '*.accessToken', '*.code', '*.identityToken'],
  ...(isProd ? {} : { transport: { target: 'pino-pretty', options: { colorize: true, translateTime: 'HH:MM:ss' } } }),
});
