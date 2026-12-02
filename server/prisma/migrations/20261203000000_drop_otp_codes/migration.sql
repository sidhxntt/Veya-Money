-- Phone sign-in is gone (the app signs in with Apple or Google), so the codes table goes too.
-- Phone numbers stay on users and group members.
DROP TABLE IF EXISTS "otp_codes";
