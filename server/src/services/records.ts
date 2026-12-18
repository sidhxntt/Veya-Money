import { z } from 'zod';
import { paise } from '../lib/validate.js';

/**
 * The personal data the app syncs. Each entity checks the fields the server relies on (money in
 * paise, days, ids) and lets everything else through, so the app can add fields without a deploy.
 */
const money = paise;
const optMoney = paise.optional();
const dayOfMonth = z.number().int().min(1).max(31);

export const ENTITIES = {
  /** A payment or money in, from SMS / email / screenshot / bill scan / by hand. */
  txn: z.object({ total: money, share: optMoney, kind: z.string(), category: z.string().optional() }).passthrough(),
  bill: z.object({ name: z.string().min(1), amount: money, due: dayOfMonth, paid: z.boolean().optional() }).passthrough(),
  subscription: z.object({ name: z.string().min(1), amount: money }).passthrough(),
  emi: z.object({ name: z.string().min(1), amount: money, day: dayOfMonth, monthsLeft: z.number().int().min(0) }).passthrough(),
  income: z.object({ name: z.string().min(1), amount: money, day: dayOfMonth, frequency: z.string() }).passthrough(),
  budget: z.object({ category: z.string(), limit: money }).passthrough(),
  goal: z.object({ name: z.string().min(1), target: money, saved: money }).passthrough(),
  rule: z.object({ match: z.string().min(1), category: z.string() }).passthrough(),
  recurring: z.object({ title: z.string().min(1), amount: money, day: dayOfMonth }).passthrough(),
  lent: z.object({ name: z.string().min(1), amount: money, direction: z.enum(['lent', 'borrowed']) }).passthrough(),
  savings: z.object({ title: z.string(), amount: money }).passthrough(),
  /** An answer kept from Wren (the tray on its screen). */
  kept: z.object({ text: z.string().max(8000) }).passthrough(),
  /** Someone in your contacts. Group members point at one through their `extra.personId`. */
  person: z.object({ name: z.string().min(1) }).passthrough(),
  /** Singletons: one per user, id "me". */
  plan: z.object({}).passthrough(),
  /** Grow's answers about the basics (and older Invest answers): question id → picked option index. */
  invest: z.object({ picks: z.record(z.string(), z.number().int().min(0).max(9)) }).passthrough(),
  settings: z.object({}).passthrough(),
  /**
   * The financial picture's answers (`docs/edge-cases.md` section V): rough holdings by type, each loan's amount
   * outstanding and rate, corrections to the app's figures. Sensitive and the user's own: never shared.
   */
  picture: z.object({
    holdings: z.record(z.string(), z.object({ amount: money }).passthrough()).optional(),
    loans: z.record(z.string(), z.object({ amount: money, rate: z.number().min(0).max(100).nullish() }).passthrough()).optional(),
    corrections: z.record(z.string(), z.object({ amount: money }).passthrough()).optional(),
    retireAge: z.number().int().min(18).max(100).nullish(),
    /** Term life cover, asked by Grow: 0 yes, 1 no, 2 no one depends on my income. */
    termCover: z.number().int().min(0).max(2).nullish(),
  }).passthrough(),
} as const;

export type Entity = keyof typeof ENTITIES;
export const entityNames = Object.keys(ENTITIES) as Entity[];
