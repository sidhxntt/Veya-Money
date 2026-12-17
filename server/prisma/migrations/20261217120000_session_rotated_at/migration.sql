-- When each session's refresh token was last rotated. The previous token is taken again for a short grace
-- period after it (REFRESH_REUSE_GRACE_SECONDS), so a phone whose reply was lost can retry.
ALTER TABLE "sessions" ADD COLUMN "rotated_at" TIMESTAMPTZ;
-- The refresh token issued at that rotation, sealed, handed back unchanged to a retry in the grace period.
ALTER TABLE "sessions" ADD COLUMN "grace_refresh" TEXT;
