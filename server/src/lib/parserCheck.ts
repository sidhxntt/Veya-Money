import vm from 'node:vm';

/**
 * Bank SMS of the kinds the app reads, made up (no real message ever leaves a phone), plus a few long, repetitive
 * ones that make a badly written pattern backtrack for ages. A new PARSER_WORDS is run over all of them before it's
 * accepted (OP4).
 */
export const SAMPLE_SMS: readonly string[] = [
  'Rs.450.00 debited from A/c XX1234 on 12-12-26 to VPA swiggy@icici. UPI Ref 634512345678. Not you? Call 18002586161',
  'INR 1,250.00 spent on HDFC Bank Card XX9876 at AMAZON PAY INDIA on 2026-12-12:10:31:22. Avl Lmt: INR 85,000.00',
  'Dear Customer, your A/c XX5678 is credited with Rs 52,000.00 on 01-Dec-26 by NEFT from ACME PVT LTD SALARY. Bal Rs 61,240.12',
  'Sent Rs.200.00 From HDFC Bank A/C *1234 To Asha Kapoor On 12/12/26 Ref 634598765432 Not You? Call 18002586161/SMS BLOCK UPI to 7308080808',
  'Your SBI Card ending 4321 statement is generated. Total Amt Due Rs 12,345.00, Min Amt Due Rs 620.00, due by 18-Dec-26.',
  'Rs 3,499 will be debited from your a/c XX1111 on 15-Dec-26 towards your SIP in XYZ Mutual Fund. Ignore if already paid.',
  'Get flat 10% cashback up to Rs 500 on your next UPI payment! Use code SAVE10. T&C apply. Valid till 31-Dec.',
  'Txn of INR 2,000.00 failed on your Kotak Debit Card XX2222 at RELIANCE FRESH due to insufficient balance.',
  'ICICI Bank Acct XX333 debited for Rs 9,999.00 on 10-Dec-26; BESCOM credited. UPI:634500001111. Call 18002662 for dispute.',
  'Rs.1,000.00 withdrawn at ATM NFS SBI ANDHERI from A/c XX4444 on 11-12-26. Avl bal Rs 22,013.55',
  'आपके खाते XX5555 से रु 750.00 डेबिट किए गए 12-12-26 को. UPI संदर्भ 634511112222',
  'Refund of Rs 899.00 from MYNTRA credited to your Axis Bank Card XX6666 on 09-Dec-26.',
  'Amount of Rs 5,000 is blocked on your card XX7777 for HOTEL BOOKING. It will be released after checkout.',
  'Annual fee of Rs 499 + GST Rs 89.82 levied on your card XX8888.',
  'Your order #405-1234567 has been shipped and will be delivered by 14 Dec.',
  `Rs ${'1,'.repeat(400)}00 debited`,
  'a'.repeat(3000) + '!',
  ' '.repeat(3000) + 'x',
  'Rs.' + '9'.repeat(2000) + ' debited ' + 'from '.repeat(400),
  ('debited credited ').repeat(300),
];

/** The longest a whole list may take over every sample. The app does the same with its own time limit. */
export const PARSER_TIME_LIMIT_MS = 250;

type Words = { lists: Partial<Record<string, { add?: string[]; pattern?: string }>> };

/**
 * Runs each list's patterns over the sample SMS with a time limit (the regular expressions run in a sandbox that's
 * stopped when the time is up). Returns the first list that's too slow, or null when every list is quick enough.
 */
export function slowParserList(words: Words, limitMs = PARSER_TIME_LIMIT_MS): string | null {
  const script = new vm.Script(`
    for (const p of patterns) { const r = new RegExp(p, 'giu'); for (const t of texts) { r.lastIndex = 0; let m; while ((m = r.exec(t)) !== null) { if (m[0] === '') r.lastIndex += 1; } } }`);
  for (const [name, list] of Object.entries(words.lists)) {
    const patterns = [...(list?.add ?? []), ...(list?.pattern ? [list.pattern] : [])];
    if (patterns.length === 0) continue;
    try {
      script.runInNewContext({ patterns, texts: SAMPLE_SMS }, { timeout: limitMs });
    } catch {
      return name;
    }
  }
  return null;
}
