declare global {
  namespace Express {
    interface Request {
      /** Set by requireAuth. */
      userId?: string;
      sessionId?: string;
      /** The route pattern that answered (`/v1/groups/:groupId`), set by httpMetrics. Never real ids. */
      routePattern?: string;
    }
  }
}
export {};
