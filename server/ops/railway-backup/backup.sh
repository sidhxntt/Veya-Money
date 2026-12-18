#!/bin/sh
# Dumps the database, checks the dump restores, uploads it, and deletes dumps older than KEEP_DAYS.
# Environment: DATABASE_URL, BUCKET, S3_ENDPOINT, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_DEFAULT_REGION,
# KEEP_DAYS (default 30).
#
# Restore one (from a Mac with the AWS CLI and the bucket's keys):
#   1. Stop the API and the worker, so nothing writes while it restores.
#   2. aws s3 cp s3://$BUCKET/postgres/<file>.dump . --endpoint-url $S3_ENDPOINT
#      pg_restore --clean --if-exists --no-owner --no-privileges -d "$DATABASE_URL" <file>.dump
#   3. psql "$DATABASE_URL" -f after-restore.sql
#      Phones hold sync cursors from the sequences as they were before the restore, which are now further on than
#      the restored ones: this moves both sequences well past any value they reached, so a new change is never
#      hidden behind a phone's cursor.
#   4. Set DATA_EPOCH on the API to a new value (the restore's date, e.g. 2026-12-19-restore) and start the API and
#      the worker. Each phone sees the new value at its next open (GET /v1/app/config), drops what it pulled and
#      fetches everything again, so rows the restore took back disappear from it too. Its unsaved changes are kept
#      and sent.
set -eu

stamp=$(date -u +%Y-%m-%dT%H-%MZ)
file="/tmp/veyamoney-$stamp.dump"
key="postgres/veyamoney-$stamp.dump"
s3() { aws --endpoint-url "$S3_ENDPOINT" "$@"; }

echo "backup: dumping"
pg_dump --format=custom --no-owner --no-privileges --file="$file" "$DATABASE_URL"
size=$(wc -c < "$file")

# A dump nobody can restore isn't a backup: restore it into a scratch database, count the tables, drop it.
check="restore_check_$(date -u +%s)"
admin=$(echo "$DATABASE_URL" | sed -E 's#/[^/?]+(\?|$)#/postgres\1#')
psql "$admin" -qc "CREATE DATABASE $check"
target=$(echo "$DATABASE_URL" | sed -E "s#/[^/?]+(\\?|\$)#/$check\\1#")
pg_restore --no-owner --no-privileges --exit-on-error -d "$target" "$file"
tables=$(psql "$target" -tAc "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'")
psql "$admin" -qc "DROP DATABASE $check"
[ "$tables" -gt 0 ] || { echo "backup: restore check found no tables"; exit 1; }
echo "backup: restore check ok ($tables tables)"

s3 s3 cp "$file" "s3://$BUCKET/$key" --only-show-errors
echo "backup: uploaded $key ($size bytes)"

# Keep KEEP_DAYS days: keys carry their date, so anything sorting before the cutoff goes.
cutoff=$(date -u -d "@$(( $(date +%s) - ${KEEP_DAYS:-30} * 86400 ))" +%Y-%m-%d)
s3 s3 ls "s3://$BUCKET/postgres/" | awk '{print $4}' | while read -r name; do
  day=$(echo "$name" | sed -nE 's/^veyamoney-([0-9]{4}-[0-9]{2}-[0-9]{2}).*/\1/p')
  if [ -n "$day" ] && [ "$day" \< "$cutoff" ]; then
    s3 s3 rm "s3://$BUCKET/postgres/$name" --only-show-errors && echo "backup: removed $name"
  fi
done
echo "backup: done"
