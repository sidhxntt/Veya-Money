-- GP5: someone with the app put straight into a group (no invite opened) is "added, not yet kept" until they keep
-- it. Until then they can leave whatever the group says they owe. Null on every row that joined by itself.
ALTER TABLE "group_members" ADD COLUMN "added_by" UUID;
ALTER TABLE "group_members" ADD COLUMN "accepted_at" TIMESTAMPTZ;
-- GP6: the last time someone else changed this place's UPI ID or phone number, and who (their member id).
ALTER TABLE "group_members" ADD COLUMN "contact_changed_by" UUID;
ALTER TABLE "group_members" ADD COLUMN "contact_changed_at" TIMESTAMPTZ;

-- GP5: people you've blocked can't put you into a group.
CREATE TABLE "blocks" (
    "user_id" UUID NOT NULL,
    "blocked_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "blocks_pkey" PRIMARY KEY ("user_id", "blocked_id")
);

CREATE INDEX "blocks_blocked_id_idx" ON "blocks"("blocked_id");

ALTER TABLE "blocks" ADD CONSTRAINT "blocks_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "blocks" ADD CONSTRAINT "blocks_blocked_id_fkey" FOREIGN KEY ("blocked_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
