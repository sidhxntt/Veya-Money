import type { Request } from 'express';
import { z, type ZodTypeAny } from 'zod';
import { badRequest } from './errors.js';

/** Parse and validate part of a request; throws a 400 with field errors. */
export function parse<T extends ZodTypeAny>(schema: T, value: unknown): z.infer<T> {
  const result = schema.safeParse(value);
  if (!result.success) throw badRequest('Check the highlighted fields', result.error.flatten());
  return result.data;
}

export const body = <T extends ZodTypeAny>(req: Request, schema: T) => parse(schema, req.body);
export const query = <T extends ZodTypeAny>(req: Request, schema: T) => parse(schema, req.query);

/** The most one amount can be: ₹10,00,00,000 (₹10 crore), in paise. The app holds back anything above it. */
export const MAX_PAISE = 10_000_000_000;

/** Whole paise, never floats. Up to ₹10 crore per amount (`MAX_PAISE`). */
export const paise = z.number().int().nonnegative().max(MAX_PAISE);
export const uuid = z.string().uuid();
/**
 * A calendar day. A day past the month's end (31 November, 30 February) moves to the month's last day, as bill
 * reminders already do, so a row saved for "the 31st" is never an impossible date. A month outside 01-12 is refused.
 */
export const day = z.string().regex(/^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/, 'Use YYYY-MM-DD').transform((value) => {
  const [y, m, d] = value.split('-').map(Number) as [number, number, number];
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return d <= last ? value : `${value.slice(0, 8)}${String(last).padStart(2, '0')}`;
});

/** India's date, YYYY-MM-DD, `days` from now: the calendar the app and the reminders use. */
export const indiaDay = (days = 0, now = Date.now()) => new Date(now + 5.5 * 3600_000 + days * 86_400_000).toISOString().slice(0, 10);

/**
 * A day that has happened (DT4): no later than tomorrow in India, which leaves room for a phone a few hours ahead.
 * The app's pickers stop at today; this catches a clock set wrong or an old app.
 */
export const pastDay = day.refine((value) => value <= indiaDay(1), "That date hasn't happened yet");
