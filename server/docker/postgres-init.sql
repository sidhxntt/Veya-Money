-- Runs once, when the Postgres volume is first created. The test suite uses its own database.
CREATE DATABASE finance_test OWNER finance;
