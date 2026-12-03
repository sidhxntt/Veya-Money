-- Phones that schedule their own bill and EMI reminders (the daily push skips them while they are active).
ALTER TABLE "devices" ADD COLUMN "local_reminders" BOOLEAN NOT NULL DEFAULT false;
