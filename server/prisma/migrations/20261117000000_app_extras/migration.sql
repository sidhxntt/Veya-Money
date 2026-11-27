-- App-owned details on shared group rows (shape owned by the app, never read by the server).
ALTER TABLE "groups" ADD COLUMN "extra" JSONB NOT NULL DEFAULT '{}';
ALTER TABLE "group_members" ADD COLUMN "extra" JSONB NOT NULL DEFAULT '{}';
ALTER TABLE "expenses" ADD COLUMN "extra" JSONB NOT NULL DEFAULT '{}';
ALTER TABLE "settlements" ADD COLUMN "extra" JSONB NOT NULL DEFAULT '{}';
