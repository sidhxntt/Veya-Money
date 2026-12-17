import type { Queue } from 'bullmq';
import client from 'prom-client';
import type { NextFunction, Request, Response } from 'express';
import { pool } from './db.js';

/**
 * Prometheus metrics, for Grafana (locally: `make observe`; live: Grafana Cloud via Alloy, see ops/).
 * Each process (API, worker) has its own registry with Node's own numbers (memory, CPU, event loop lag)
 * plus the ones below. Names start with `veyamoney_`.
 */
export const registry = new client.Registry();
client.collectDefaultMetrics({ register: registry, prefix: 'veyamoney_' });

const counter = (name: string, help: string, labelNames: string[] = []) =>
  new client.Counter({ name: `veyamoney_${name}`, help, labelNames, registers: [registry] });

// ---------------------------------------------------------------- API

const httpRequests = counter('http_requests_total', 'Requests answered, by route and status', ['method', 'route', 'status']);
const httpDuration = new client.Histogram({
  name: 'veyamoney_http_request_duration_seconds',
  help: 'Time to answer a request, by route',
  labelNames: ['method', 'route', 'status'],
  buckets: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10, 30],
  registers: [registry],
});

/** Times every request. The route is the pattern (`/v1/groups/:groupId`), never the real ids. */
export function httpMetrics(req: Request, res: Response, next: NextFunction) {
  const end = httpDuration.startTimer();
  // Express resets baseUrl as an error leaves a router, so note the full pattern when it picks the route.
  let route = '';
  let picked: unknown;
  Object.defineProperty(req, 'route', {
    configurable: true,
    get: () => picked,
    set: (value: { path?: string } | undefined) => {
      picked = value;
      if (value?.path !== undefined) {
        route = `${req.baseUrl}${value.path}`;
        // The error handler (and Sentry) read it there, after Express has reset baseUrl.
        req.routePattern = route.length > 1 ? route.replace(/\/$/, '') : route;
      }
    },
  });
  res.on('finish', () => {
    route ||= req.baseUrl || 'unmatched';
    if (route.length > 1) route = route.replace(/\/$/, '');
    const labels = { method: req.method, route, status: String(res.statusCode) };
    httpRequests.inc(labels);
    end(labels);
  });
  next();
}

new client.Gauge({
  name: 'veyamoney_db_pool_connections',
  help: 'Postgres connections in this process: in use, idle, and requests waiting for one',
  labelNames: ['state'],
  registers: [registry],
  collect() {
    this.set({ state: 'total' }, pool.totalCount);
    this.set({ state: 'idle' }, pool.idleCount);
    this.set({ state: 'waiting' }, pool.waitingCount);
  },
});

/** Wren: answers by outcome, and tokens by direction. */
export const wrenRequests = counter('wren_requests_total', 'Wren answers from the server, by outcome', ['result']);
export const wrenTokens = counter('wren_tokens_total', 'Tokens Wren used', ['direction']);
// Start every known series at 0, so dashboards show a line (not "no data") before the first event.
for (const result of ['answered', 'declined', 'error']) wrenRequests.inc({ result }, 0);
for (const direction of ['input', 'output']) wrenTokens.inc({ direction }, 0);

/**
 * Auto-logging, by iOS version (major.minor, so a break in a point release shows): each payment a Shortcuts
 * automation hands the app, and each time a signed-in app opens. When an iOS update breaks automations, its
 * captures per open fall behind the other versions' (alert "Auto-logging quiet on one iOS version").
 */
export const captures = counter('captures_total', 'Payments handed to the app by Shortcuts, by channel and iOS version', ['channel', 'ios']);
export const appOpens = counter('app_opens_total', 'Signed-in app launches and returns to the app, by iOS version', ['ios']);

/**
 * Bank SMS the app was handed and couldn't read, by bank (a fixed list), why (no amount, no money-in or -out word,
 * or which "not a payment" check stopped it) and which word lists the phone had (`builtin`, the server's
 * `current` PARSER_WORDS, or an `older` one). Never the message, an amount or a name. A jump for one bank means it
 * changed its wording (alert "Bank SMS going unread"): fix with PARSER_WORDS.
 */
export const smsUnread = counter('sms_unread_total', 'Bank SMS the app could not read, by bank, reason and word lists', ['bank', 'reason', 'words']);
/** SMS people chose to send because one was read wrong (`/v1/captures/report`), by bank and what was wrong. */
export const smsReports = counter('sms_reports_total', 'SMS people sent in because one was read wrong, by bank and problem', ['bank', 'problem']);

/** The iOS version the app sends, as major.minor (`X-iOS-Version: 27.1` gives "27.1", "27" gives "27.0").
 *  Only plausible ones (iOS 18 to 40, minor up to 9) become labels, so a made-up header can't run up
 *  thousands of series; anything else is "other", and apps from before it was sent are "unknown". */
export function iosVersion(req: Request): string {
  const header = req.header('x-ios-version');
  if (!header) return 'unknown';
  const match = /^(\d{2})(?:\.(\d{1,2}))?(?:\.\d+)*$/.exec(header);
  const major = Number(match?.[1]), minor = Number(match?.[2] ?? 0);
  return match && major >= 18 && major <= 40 && minor <= 9 ? `${major}.${minor}` : 'other';
}

// ---------------------------------------------------------------- worker

export const pushesSent = counter('push_notifications_total', 'Push notifications sent to devices, by APNs environment and result', ['environment', 'result']);
export const jobsDone = counter('jobs_total', 'Background jobs finished, by queue and result', ['queue', 'result']);
export const remindersQueued = counter('reminders_queued_total', 'Bill and EMI reminders queued by the daily run');
for (const environment of ['sandbox', 'production']) for (const result of ['sent', 'failed']) pushesSent.inc({ environment, result }, 0);
for (const queue of ['push', 'reminders', 'cleanup']) for (const result of ['completed', 'failed']) jobsDone.inc({ queue, result }, 0);

/** Jobs waiting, delayed, running and failed in each queue (read when Prometheus scrapes). */
export function watchQueues(queues: Queue[]) {
  new client.Gauge({
    name: 'veyamoney_queue_jobs',
    help: 'Background jobs in each queue, by state',
    labelNames: ['queue', 'state'],
    registers: [registry],
    async collect() {
      for (const q of queues) {
        const counts = await q.getJobCounts('waiting', 'delayed', 'active', 'failed');
        for (const [state, n] of Object.entries(counts)) this.set({ queue: q.name, state }, n);
      }
    },
  });
}
