-- Where a member's UPI ID came from (UP5): the account whose phone set it (their own, when they joined or changed
-- their profile; or whoever added or edited the place) and when. Settle up shows it beside the ID, so an old or
-- mistyped one is easier to spot. Both stay empty for IDs set before this.
ALTER TABLE "group_members" ADD COLUMN "upi_set_by" UUID;
ALTER TABLE "group_members" ADD COLUMN "upi_set_at" TIMESTAMPTZ;
