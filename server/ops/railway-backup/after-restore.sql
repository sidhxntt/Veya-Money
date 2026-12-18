-- Run once after restoring a backup (see backup.sh, step 3), before the API starts again.
-- Phones hold sync cursors from these sequences as they were before the restore. The restored sequences are behind
-- those, so new changes would get numbers a phone thinks it has already pulled. Moving both a billion past the
-- highest number in use puts every new change after any cursor a phone could hold.
SELECT setval('records_seq', GREATEST((SELECT COALESCE(max(seq), 0) FROM records), (SELECT last_value FROM records_seq)) + 1000000000);
SELECT setval('group_seq', GREATEST(
  (SELECT COALESCE(max(seq), 0) FROM groups), (SELECT COALESCE(max(seq), 0) FROM group_members),
  (SELECT COALESCE(max(seq), 0) FROM expenses), (SELECT COALESCE(max(seq), 0) FROM settlements),
  (SELECT last_value FROM group_seq)) + 1000000000);
