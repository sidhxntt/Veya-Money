import * as Sentry from '@sentry/node';
import type { Breadcrumb, ErrorEvent, NodeOptions } from '@sentry/node';
import type { Request } from 'express';
import { config } from '../config.js';

/**
 * Sentry error reports for the API and the worker. Off unless SENTRY_DSN is set.
 *
 * What goes out: the error, its stack, and tags for the request id, the route pattern (never real ids) and
 * the user id. What never does: names, emails, phone numbers, amounts, SMS text, tokens, request bodies,
 * headers, cookies or query strings. `scrubEvent` and `scrubBreadcrumb` enforce that on everything sent.
 */
export function initSentry(service: 'api' | 'worker', overrides: Partial<NodeOptions> = {}): boolean {
  const dsn = overrides.dsn ?? config.SENTRY_DSN;
  if (!dsn || Sentry.isInitialized()) return Sentry.isInitialized();
  const rate: number = config.SENTRY_TRACES_SAMPLE_RATE;
  Sentry.init({
    dsn,
    environment: config.SENTRY_ENVIRONMENT ?? config.NODE_ENV,
    release: config.SENTRY_RELEASE ?? (process.env.GIT_SHA || process.env.RAILWAY_GIT_COMMIT_SHA || process.env.RELEASE || undefined),
    // 0 leaves tracing off entirely (errors only).
    ...(rate > 0 ? { tracesSampleRate: rate } : {}),
    // v11's replacement for `sendDefaultPii: false`: collect nothing personal or request-shaped. (Wren's
    // prompts hold spending summaries, so AI inputs and outputs are off too.)
    dataCollection: {
      userInfo: false,
      cookies: false,
      httpHeaders: false,
      httpBodies: [],
      urlQueryParams: false,
      databaseQueryData: false,
      queues: false,
      stackFrameVariables: false,
      genAI: { inputs: false, outputs: false },
      mcp: { inputs: false, outputs: false },
      graphQL: { document: false, variables: false },
    },
    includeLocalVariables: false,
    maxBreadcrumbs: 50,
    initialScope: { tags: { service } },
    integrations: [
      // The app's own error handler decides what's unexpected (5xx) and reports it with `reportError`,
      // so Sentry's automatic Express capture (which would also catch expected 404s and 409s) stays off.
      Sentry.expressIntegration({ shouldHandleError: false }),
    ],
    beforeSend: scrubEvent,
    beforeBreadcrumb: scrubBreadcrumb,
    ...overrides,
  });
  return true;
}

/** An unexpected error while answering a request (the error handler calls this for 5xx only). */
export function reportError(err: unknown, req: Request) {
  if (!Sentry.isInitialized()) return;
  Sentry.withScope((scope) => {
    scope.setTags({ request_id: String(req.id), route: req.routePattern ?? 'unmatched', method: req.method });
    if (req.userId) scope.setUser({ id: req.userId });
    Sentry.captureException(err, { mechanism: { type: 'express', handled: false } });
  });
}

type FailedJob = { id?: string; name: string; attemptsMade: number; opts: { attempts?: number } };

/** A background job that failed for good (retries used up). Never sends the job's data. */
export function reportJobFailure(queue: string, job: FailedJob | undefined, err: unknown) {
  if (!Sentry.isInitialized()) return;
  if (job && job.attemptsMade < (job.opts.attempts ?? 1)) return; // it will be retried
  Sentry.withScope((scope) => {
    scope.setTags({ queue, job_name: job?.name ?? 'unknown', attempts: String(job?.attemptsMade ?? 0) });
    if (job?.id) scope.setExtra('job_id', job.id);
    Sentry.captureException(err, { mechanism: { type: 'bullmq', handled: false } });
  });
}

/** Sends what's queued, then stops (on shutdown). */
export async function closeSentry(timeoutMs = 2000) {
  if (Sentry.isInitialized()) await Sentry.close(timeoutMs);
}

const SENSITIVE_DATA = /body|payload|cookie|authorization|token|query/i;
const stripQuery = (url: string) => url.split(/[?#]/)[0] ?? url;

/** Keeps the error and its tags; drops request bodies, headers, cookies, query strings and anything personal. */
export function scrubEvent(event: ErrorEvent): ErrorEvent {
  if (event.request) {
    event.request = {
      method: event.request.method,
      url: event.request.url ? stripQuery(event.request.url) : undefined,
    };
  }
  event.user = event.user?.id ? { id: String(event.user.id) } : undefined;
  if (event.breadcrumbs) event.breadcrumbs = event.breadcrumbs.map(scrubBreadcrumb).filter((b): b is Breadcrumb => b !== null);
  for (const ex of event.exception?.values ?? []) {
    // Prisma's "Invalid `prisma.x.y()` invocation" messages print the query's arguments (names, amounts):
    // keep only the last line, which says what went wrong.
    if (ex.value && /invocation/.test(ex.value)) {
      ex.value = ex.value.trim().split('\n').filter((l) => l.trim()).pop()?.trim() ?? ex.type ?? 'error';
    }
  }
  delete event.extra?.body;
  return event;
}

/** Console lines and anything carrying a body go; URLs lose their query strings. */
export function scrubBreadcrumb(crumb: Breadcrumb): Breadcrumb | null {
  if (crumb.category === 'console') return null;
  const data = crumb.data;
  if (data) {
    if (Object.keys(data).some((k) => /body/i.test(k))) return null;
    const kept: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(data)) {
      if (SENSITIVE_DATA.test(k)) continue;
      kept[k] = typeof v === 'string' && k === 'url' ? stripQuery(v) : v;
    }
    crumb.data = kept;
  }
  return crumb;
}
