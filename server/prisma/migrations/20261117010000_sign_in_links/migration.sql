-- AlterTable
ALTER TABLE "users" ADD COLUMN     "apple_refresh_token" TEXT,
ADD COLUMN     "email" TEXT,
ADD COLUMN     "google_sub" TEXT;

-- CreateIndex
CREATE UNIQUE INDEX "users_google_sub_key" ON "users"("google_sub");
