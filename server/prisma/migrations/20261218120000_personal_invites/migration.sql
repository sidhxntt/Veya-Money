-- A personal invite is for one member who was added by name and hasn't joined: it works once, for them.
-- AlterTable
ALTER TABLE "invites" ADD COLUMN "member_id" UUID;

-- CreateIndex
CREATE INDEX "invites_member_id_idx" ON "invites"("member_id");
