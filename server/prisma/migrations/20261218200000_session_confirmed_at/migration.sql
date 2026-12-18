-- When the phone proved it has the refresh token issued at the last rotation (an access token from that
-- rotation was used). Until then the token before it can still be retried: see POST /v1/auth/refresh.
ALTER TABLE "sessions" ADD COLUMN "confirmed_at" TIMESTAMPTZ;
