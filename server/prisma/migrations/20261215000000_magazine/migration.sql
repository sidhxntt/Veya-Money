-- The weekly money magazine: one issue a week, the same for everyone (src/services/magazine.ts). Nothing about anyone in it.
-- CreateTable
CREATE TABLE "magazine_issues" (
    "week" DATE NOT NULL,
    "content" JSONB NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "magazine_issues_pkey" PRIMARY KEY ("week")
);
