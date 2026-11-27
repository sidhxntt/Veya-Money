declare global {
  namespace Express {
    interface Request {
      /** Set by requireAuth. */
      userId?: string;
      sessionId?: string;
    }
  }
}
export {};
