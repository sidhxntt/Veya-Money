-- SMS people choose to send because the app read one wrong (POST /v1/captures/report). Every digit is replaced on
-- the phone before it goes, and a report isn't linked to anyone's account. The cleanup job deletes them after 90 days.
CREATE TABLE "sms_reports" (
    "id" UUID NOT NULL,
    "text" TEXT NOT NULL,
    "bank" TEXT NOT NULL,
    "problem" TEXT NOT NULL,
    "words" INTEGER NOT NULL DEFAULT 0,
    "app_version" TEXT,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "sms_reports_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "sms_reports_created_at_idx" ON "sms_reports"("created_at");
