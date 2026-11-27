/** An error with an HTTP status and a stable code the app can switch on. */
export class HttpError extends Error {
  constructor(public status: number, public code: string, message: string, public details?: unknown) {
    super(message);
  }
}

export const badRequest = (message: string, details?: unknown) => new HttpError(400, 'bad_request', message, details);
export const unauthorized = (message = 'Sign in again') => new HttpError(401, 'unauthorized', message);
export const forbidden = (message = 'Not allowed') => new HttpError(403, 'forbidden', message);
export const notFound = (what = 'Not found') => new HttpError(404, 'not_found', what);
export const conflict = (message: string, details?: unknown) => new HttpError(409, 'conflict', message, details);
export const tooMany = (message = 'Too many attempts, try again later') => new HttpError(429, 'rate_limited', message);
export const unavailable = (message: string) => new HttpError(503, 'unavailable', message);
