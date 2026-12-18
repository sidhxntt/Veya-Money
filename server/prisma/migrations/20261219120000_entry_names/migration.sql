-- Who did what, by name, kept with each entry (GE15): the name a person had in the group when they added an expense,
-- recorded a settle-up, or did anything in its history. Still there after they leave or delete their account.
ALTER TABLE "expenses" ADD COLUMN "created_by_name" TEXT;
ALTER TABLE "settlements" ADD COLUMN "created_by_name" TEXT;
ALTER TABLE "group_events" ADD COLUMN "actor_name" TEXT;
