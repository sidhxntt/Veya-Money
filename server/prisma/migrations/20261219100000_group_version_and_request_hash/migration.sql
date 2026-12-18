-- SY7: a group's settings carry a version. A phone sends the one it last saw with a change, so two members
-- changing the settings at once get a conflict (with the server's copy) instead of one silently undoing the other.
ALTER TABLE "groups" ADD COLUMN "version" INTEGER NOT NULL DEFAULT 1;

-- OP5: a hash of the request body stored with each Idempotency-Key, so the same key sent with a different body
-- is refused instead of replaying the first answer. Null for keys stored before this.
ALTER TABLE "idempotency_keys" ADD COLUMN "body_hash" TEXT;
