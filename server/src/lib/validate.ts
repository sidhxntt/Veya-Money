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
export const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use YYYY-MM-DD');
