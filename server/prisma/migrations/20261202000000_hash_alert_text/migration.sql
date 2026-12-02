-- Bank alert text stays on the phone. Payments synced before that carried it as data.rawText;
-- keep only its SHA-256 (data.rawHash, lower-case hex of the UTF-8 text, as the app makes it).
-- updated_at is left alone: the app ages monthsAgo by it for rows saved before inMonth existed.
UPDATE "records"
SET "data" = ("data" - 'rawText') || jsonb_build_object('rawHash', encode(sha256(convert_to("data"->>'rawText', 'UTF8')), 'hex')),
    "version" = "version" + 1,
    "seq" = nextval('records_seq')
WHERE "entity" = 'txn' AND jsonb_typeof("data"->'rawText') = 'string';
