-- Sessions keep the previous refresh token's hash on the same row (no extra row per refresh).
ALTER TABLE "sessions" ADD COLUMN "previous_hash" TEXT;
CREATE INDEX "sessions_previous_hash_idx" ON "sessions"("previous_hash");

-- Each member's balance and each group's total, kept up to date with every change, so listing your
-- groups doesn't re-add every expense.
ALTER TABLE "group_members" ADD COLUMN "net" BIGINT NOT NULL DEFAULT 0;
ALTER TABLE "groups" ADD COLUMN "total" BIGINT NOT NULL DEFAULT 0;

WITH flows AS (
  SELECT p.member_id, p.amount AS v FROM expense_payers p JOIN expenses e ON e.id = p.expense_id WHERE NOT e.deleted
  UNION ALL SELECT s.member_id, -s.amount FROM expense_splits s JOIN expenses e ON e.id = s.expense_id WHERE NOT e.deleted
  UNION ALL SELECT from_member, amount FROM settlements WHERE NOT deleted
  UNION ALL SELECT to_member, -amount FROM settlements WHERE NOT deleted
)
UPDATE group_members m SET net = n.net FROM (SELECT member_id, SUM(v) AS net FROM flows GROUP BY member_id) n
WHERE m.id = n.member_id;

UPDATE groups g SET total = t.total FROM (
  SELECT e.group_id, SUM(s.amount) AS total FROM expense_splits s JOIN expenses e ON e.id = s.expense_id
  WHERE NOT e.deleted GROUP BY e.group_id
) t WHERE g.id = t.group_id;

-- The group change feed reads members by group and cursor; the expense list by group, deleted and date.
DROP INDEX "group_members_group_id_idx";
CREATE INDEX "group_members_group_id_seq_idx" ON "group_members"("group_id", "seq");
CREATE INDEX "expenses_group_id_deleted_spent_on_idx" ON "expenses"("group_id", "deleted", "spent_on");
