# Nightly Postgres backup for Railway (a cron service: it runs backup.sh, then exits). pg_dump matches the
# database's major version (18), and the AWS CLI uploads to the "backups" bucket.
FROM postgres:18-alpine
RUN apk add --no-cache aws-cli
COPY backup.sh /backup.sh
CMD ["sh", "/backup.sh"]
