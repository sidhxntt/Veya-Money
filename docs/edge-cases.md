# Veya Money auto-logging: every edge case

Dec 16, 2026 · @Siddhant Gupta

As of 18 Dec 2026, 258 of the 291 scenarios are handled. The statuses were re-marked that day against the code and tests on main; the tests were read, not run. Still open: 8 gaps (E9, N2, N6, R1, R2, R3, R16, T10), 17 partly handled (C8, F6, I18, K9, N1, O5, R11, R12, R14, R15, S2, S12, S14, S21, S23, S24, S26) and 8 to check on an iPhone (A5, A6, A14, A17, A21, A22, O9, Q5).

## How to read this

Auto-logging handles the common bank SMS well. The open risks sit in six places: SMS that never reach the app, small payments that will stop sending SMS in January 2027, money moving between your own accounts and cards, messages that look like payments but aren't, payments the app logs twice, and things the app learns that don't survive a relaunch.

There are 291 scenarios: 258 handled, 17 partly handled, 8 gaps and 8 to check on an iPhone. No product decision is open; each one has an answer in its last column. Sections A to Q cover auto-logging, R covers the Groups tab, and S, T and U cover the Goals & plans tab. Section V is a proposal for a financial picture that both plans should read from. Each row is one scenario, and the letter in its ID is its section.

- **Handled**: the code deals with it, and in most cases a test covers it.
- **Partly**: it works in the plain case and fails in a named one.
- **Gap**: it's wrong or missing today.
- **Check on iPhone**: it depends on how iOS or Shortcuts behaves, which can't be told from the code.
- **Decide**: it's a product choice, not a bug.

Statuses come from reading the current code, including the uncommitted 15 December round, and its tests. Nothing here was run on an iPhone. Example SMS are written in the usual Indian bank style, not copied from any bank. This list replaces `checklist.md`, whose 144 cases were written before the 3 December overhaul and are mostly fixed.

## A. Getting the SMS into the app

An SMS can be lost before the app reads it: the action waits on the network before it writes anything to disk, and it never learns who sent the message.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| A1 | The app is closed when the SMS arrives (the usual case) | The action loads your account first, logs the payment and saves before it ends. | Handled |  |
| A2 | Signed out, or onboarding not finished | Kept on the phone (up to 200, for 30 days), logged at the next sign-in. A notification says a payment is waiting. | Handled |  |
| A3 | Weak network at the moment you pay (basement shop, metro) | The SMS is written to the waiting queue before anything waits. In the background the account opens from the phone’s saved copy, with no server request. The SMS leaves the queue once the account holding it is saved. | Handled | Write the SMS to the queue first. Log from the phone's saved copy without waiting for the server. Remove it from the queue only after the save. |
| A4 | The app crashes, or iOS kills it, between logging and saving | The SMS stays in the waiting queue until the account holding it is saved, so the next run logs it. If the first copy was saved after all, the duplicate check keeps it to one row. | Handled | Same fix as A3. |
| A5 | SMS arrives after a restart, before the phone's first unlock | Built: before the first unlock the action reads and writes nothing, posts “A payment wasn’t logged”, and never logs out. The session is read again once the phone is unlocked. Not yet tried on a restarted phone. | Check on iPhone | If protected data isn't available, do nothing and exit. Read the session again once it is. Test on a restarted, locked phone. |
| A6 | Phone locked, after its first unlock | Should run, since the automation is set to Run Immediately. | Check on iPhone | Confirm with the phone locked for an hour. |
| A7 | The session needs renewing during a background run | A background run never renews the session: a 401 there waits for the app to open. The server takes the previous refresh token again for 5 minutes after a rotation and hands back the same new token. | Handled | In background runs never renew: log on the saved copy and sync when the app opens. On the server, accept the previous refresh token for a short grace period. |
| A8 | The SMS has none of the three trigger words (Rs, INR, A/c) | A fourth ready-made automation, “SMS with ₹”, catches alerts written with the sign and "Acct". | Handled | Add a fourth ready-made automation for "₹". Check real SMS from each bank for other wordings. |
| A9 | One SMS matches two or three trigger words | Logged once, and counted for the server once: an SMS seen again within ten minutes isn’t counted again. | Handled | Count each SMS once, by its fingerprint, before reporting. |
| A10 | A message from a person, not a bank (a friend's iMessage: "I paid Rs 450 for dinner") | The action takes the automation’s Sender as an optional input. A phone number, email address or contact goes to review with the reason, and teaches nothing: no account, balance, bill tick, income or split. Automations made before this pass only the text and work as before. | Handled | Pass the sender to the action as an optional second input. Trust only alphanumeric sender IDs (VM-HDFCBK, JD-SBIUPI-S). Ignore phone numbers, or flag them in review. |
| A11 | Promotional SMS | With the sender passed, a header ending in P (promotional, under the [TRAI header rule](https://help.zoho.com/portal/en/community/topic/important-update-trai-mandates-new-sms-header-format)) is dropped before anything loads. | Handled | With the sender (A10), drop every P message. |
| A12 | The same SMS delivered twice | Logged once, by its fingerprint. | Handled |  |
| A13 | Two real payments whose SMS are word-for-word identical (same shop, amount and date; no reference, time or balance in the text) | Identical text is a repeat only within two minutes of the first. Later than that, it is logged as a new payment. | Handled | Use arrival time: identical text within two minutes is a repeat; later it is a new payment. |
| A14 | A long alert split into two SMS | The first part logs; the second has no amount and is ignored. If the shop's name is in part two, it is lost. | Check on iPhone | Check whether iOS joins the parts before the automation sees them. |
| A15 | SMS delayed by hours or days | The date in the SMS decides the day and month. An SMS with no date lands on the day it arrives, which is the best that can be done. | Handled | Nothing to fix for dated SMS. Undated ones can't be placed better. |
| A16 | SMS out of order (refund before purchase, credit before debit) | A refund takes the purchase's category when the purchase arrives. Pairs match in either order. | Handled |  |
| A17 | Bank alerts sent as RCS, or filed by iOS under Transactions, Promotions or Junk | Unknown whether Message automations fire for these. | Check on iPhone | Test each on iOS 18 and iOS 27. |
| A18 | Two iPhones both running the automation | Each logs it. Sync keeps one, the same one on both. | Handled |  |
| A19 | Bank SMS switched off in the app, then on again | SMS that came while it was off are gone. | Handled | Don’t keep them. Off must mean off. Say so beside the switch. |
| A20 | Automation deleted, switched off by an iOS update, or left on "Run After Confirmation" | The app still can't see Shortcuts. It shows Quiet after three times your usual gap between bank SMS, from two days to a week. | Handled | Seven days is long for someone who pays daily. Use each person's own rhythm, say three times their usual gap. |
| A21 | App offloaded by iOS ("Offload Unused Apps"), Low Power Mode, or Background App Refresh off | Unknown. An offloaded app can't run the action at all. | Check on iPhone | Test each. Say so in the setup guide if one of them stops logging. |
| A22 | A burst of SMS (salary day, ten alerts in a minute) | They run one at a time, and each saves on its own. | Check on iPhone | Measure the time per SMS from a cold start on an older iPhone. |
| A23 | The app stays in memory across a month change | It reloads first, so the payment counts for the right month. | Handled |  |
| A24 | Payments made before installing the app | Several bank SMS pasted at once each log on their own date, with one summary. Bank statements aren’t imported. | Handled | Options: paste several alerts at once, import a bank statement (PDF or CSV), Account Aggregator. |

## B. Is it a real payment?

Most messages that only mention money are filtered out. The misses are debits that bounced, questions from the bank, and languages other than English and Hindi.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| B1 | Failed or declined payment | Not logged. | Handled |  |
| B2 | Advance notice ("will be debited on 5 Dec", the AutoPay notice a day before) | Not logged. The real debit's own SMS is. | Handled |  |
| B3 | Mandate or AutoPay set up, changed or cancelled | Not logged. | Handled |  |
| B4 | OTP message that names an amount and a shop | Not logged. | Handled |  |
| B5 | Offers, cashback promotions, loan offers, KYC threats, prize messages | Not logged. A real cashback credit still is. | Handled |  |
| B6 | Bill, card and premium reminders; card statement messages | Not logged. A card reminder updates that card's dues and limit. | Handled |  |
| B7 | Shop and app messages (order placed, delivered, refund initiated) | Not logged. The bank's own credit is, when it comes. | Handled |  |
| B8 | A card purchase converted to EMIs | The notice is ignored. The purchase was already logged. | Handled |  |
| B9 | Card holds, pre-authorisations, UPI collect requests | Not logged. | Handled |  |
| B10 | Balance-only message; Rs 0 or Re 1 verification debit | Not logged as a payment. A balance-only SMS refreshes that account’s balance, and is checked like any other (N3). | Handled | Use it to refresh that account's balance. |
| B11 | Scam SMS made to look like a bank alert | A message from a person waits in review. One that names no bank and digits that aren’t yours, when you already have accounts, waits in review and isn’t learnt. Keeping it vouches for the account. | Handled | Sender check (A10). Flag digits never seen before at a bank you already have. |
| B12 | A debit that bounced: NACH, ECS or cheque "returned unpaid", "dishonoured", "bounced" | A returned, dishonoured or bounced NACH, ECS or cheque debit logs nothing, says it bounced (naming the EMI it matches) and leaves the EMI unticked. The bounce charge logs as a fee. A debit that comes back unpaid unticks what it ticked. | Handled | Treat as not paid: log nothing, leave the EMI unpaid, say it bounced. Log the bounce charge when its SMS comes. |
| B13 | A cheque you deposited: "sent for clearing", then cleared or returned | A cheque still clearing isn't money in. A returned one undoes its row by cheque number, or adds nothing. | Handled | Wait for the cleared SMS. Match a return by cheque number. |
| B14 | The bank asks: "Did you make a txn of Rs 25,000 at XYZ? Reply YES or NO" | A question from the bank with reply instructions isn’t logged as a payment. | Handled | A question with reply instructions isn't a payment. |
| B15 | Tax deducted ("TDS of Rs 500 deducted") | Logged as tax deducted: not spending, and not sent to review. | Handled | Log it as tax deducted: not spending, and no review. |
| B16 | Reward points or vouchers ("points worth Rs 500 redeemed") | Points or vouchers count only when the SMS says an account or card was credited. | Handled | Count it only when the SMS says an account or card was credited. |
| B17 | SMS for someone else's account on this phone (a parent's account on your number, a spouse's add-on card, the last owner of a recycled number) | The first payment from an account the app hasn’t seen asks whether it is yours. An account you keep isn’t asked about again. | Handled | The first time a new account appears, ask "Is ••1234 yours?" |
| B18 | SMS in Hindi | Read. | Handled |  |
| B19 | SMS in Tamil, Telugu, Kannada, Marathi, Bengali, Gujarati or Malayalam | Debit, credit, balance and rupee words are read in seven more Indian languages. Whether the Shortcuts trigger fires for them still depends on its filter words. | Handled | Add the debit, credit and balance words per language, starting with what public-sector banks send. |

## C. Reading the amount

Rupee amounts are read well. Foreign currencies and very large numbers are the weak spots.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| C1 | Rs, INR or ₹ before or after the number; commas; lakh and crore; Hindi रु | Read. | Handled |  |
| C2 | No currency at all ("debited for 450.00", "Amt: 450.00") | Read. | Handled |  |
| C3 | Several amounts in one SMS (payment, balance, limit, amount due), in any order | Takes the first that isn't a balance, limit or due. | Handled |  |
| C4 | An amount in parts ("Rs 450 + Rs 50 tip") | Added up. | Handled |  |
| C5 | Paise | Rounded to the whole rupee. Under 50 paise is ignored. | Handled | Keep whole rupees. Totals can differ from the bank's by a few rupees a month. |
| C6 | A withdrawal and its charge in one SMS ("Rs 10,000 withdrawn. Charges Rs 23.60") | A withdrawal and its charge in one SMS log as two rows. | Handled | Log the charge as a second row. |
| C7 | Foreign spend with the rupee amount in the SMS | Logged in rupees with a note ("Paid USD 12.99"). | Handled |  |
| C8 | Foreign spend with no rupee amount | Waits in review at ₹0 until you type the figure. | Partly | Fill an estimate at the day's rate, marked as an estimate. Replace it when you know the bank's figure. |
| C9 | The forex markup fee SMS that follows | Logged as a fee. | Handled |  |
| C10 | A currency outside the 25 known codes (OMR, BHD, TRY, PHP, EGP, DKK, NOK, BTN and others) with no rupee amount | Any three-letter currency code in capitals on a card alert is read, so the SMS is no longer dropped. | Handled | Accept any three-letter currency code next to a number on a card alert. |
| C11 | A dollar sign that isn't US dollars (Singapore, Australian or Hong Kong dollars written with the sign) | A dollar sign with letters in front of it is read as that currency, not as US dollars. | Handled | Read the letters in front of the sign. |
| C12 | An amount above ₹10 crore, real or misread | An amount above ₹10 crore waits in review saying why, and is never sent. The server skips a record it can’t take and applies the rest. | Handled | Server: skip the bad record and apply the rest. App: hold that row back and say why. |

## D. Money in or money out

Direction is read from the words. Two wordings are misread.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| D1 | Plain "debited", "spent", "credited", "received" | Read. | Handled |  |
| D2 | Both words in one SMS ("debited from your A/c and credited to RAHUL"; "credited to beneficiary") | Phrases that settle it are checked first, then whichever word comes first. | Handled |  |
| D3 | A biller's thank-you ("We have received your payment of Rs 1,499") | Read as money out. | Handled |  |
| D4 | A credit card's "payment received" | A card bill payment, not income. | Handled |  |
| D5 | Money put on a credit card | With a shop named it's a refund. With none it's you paying the bill. | Handled |  |
| D6 | Dividends and savings interest "paid"; ATM cash not dispensed | Money in; the ATM withdrawal is cancelled. | Handled |  |
| D7 | Short forms: "Rs 450 Dr. from A/C XX1234 and Cr. to shop@ybl" | "Dr" and "Cr" set the direction when they follow a figure or account digits, or come before from, to or a/c. A balance’s own Dr/Cr and "Dr Mehta" don’t count. | Handled | Add Dr and Cr as whole words. |
| D8 | A reversal worded from the debit side ("Transaction of Rs 450 at SWIGGY has been reversed") | “Reversed”, “refunded” and "credited back" settle it as money back before word order is read. "Reversal charges" stay money out. | Handled | "Reversed", "refunded" and "credited back" should settle the direction before word order does. |

## E. Date, time and month boundaries

The date inside the SMS decides the day and the month, read in India time.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| E1 | Date and time in the SMS; date only; time only; neither | Uses what the SMS gives and fills the rest from the arrival time. A time that hasn't come yet today means yesterday. | Handled |  |
| E2 | No year ("on 02DEC") | The most recent such date. | Handled |  |
| E3 | A date more than a day ahead | Treated as a misread; the payment lands on today. | Handled |  |
| E4 | Your phone is abroad, in another time zone | Days and months stay India's, so a payment doesn't move to another day. | Handled |  |
| E5 | Paid at 23:58 on the last day; the SMS is read after midnight | A payment dated last month ticks last month’s bill or EMI, not this month’s. | Handled | Tick last month's item when the payment's date is in last month. |
| E6 | Two dates in one SMS (payment date and due date, value date or statement date) | With two dates, the one next to the debit or credit word is used. A due date never wins. | Handled | Prefer the date next to the debit or credit word. |
| E7 | Month-first dates (some international card alerts) | When a day-first reading is days away from when the SMS came and month-first fits, the arrival time is used. | Handled | Rare for Indian banks. Fall back to arrival time when the two disagree by more than two days. |
| E8 | A very old date in an SMS | An SMS dated more than about 35 days before it came goes to review with a note. | Handled | For SMS, a date more than about 35 days old should go to review with a note. |
| E9 | Salary that lands on the last working day of the month before | Counted as that month's income. One calendar month can show two salaries and the next none, and the plan's income tick is missed. | Gap | Count a salary that lands in the last three days of a month towards the next month. |
| E10 | Someone who lives outside India and uses Indian accounts | Days are still India's. | Handled | Leave as it is. |

## F. Which bank, account or card

Accounts are learnt from the digits in each SMS. The bank is read from the text, because the sender is never passed in.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| F1 | The bank signs the SMS ("-HDFC Bank", "Dear ICICI Bank customer") | Read. A bank named inside the shop's name ("paid to HDFC Life" in an ICICI alert) doesn't win over the signature. | Handled |  |
| F2 | Digits in any form: XX0937, three digits, five for Amex, a full number | Read. | Handled |  |
| F3 | The SMS never names the bank (only the sender ID does) | Known digits find the bank. With the sender passed, a bank’s header (VM-HDFCBK) names the bank when the SMS doesn’t. | Handled | With the sender (A10), match the sender codes the code already lists. |
| F4 | Two accounts at one bank; a card and an account at one bank | Kept apart by digits and kind. | Handled |  |
| F5 | The other side's digits match one of yours (a friend's account ends 0937, like yours) | Digits that only end like an account of yours, with another bank or none named and no name or UPI ID of yours, are asked about. | Handled | Require the bank to match too, or a second sign (your name, your UPI ID). Otherwise ask. |
| F6 | A debit card at a bank where you hold two accounts | The spend can't be tied to either account, and the balance in that SMS is kept under the bank alone. | Partly | Learn which account a card draws on from an SMS that names both. |
| F7 | A card is replaced or renewed (new digits) | An old card can be merged into its replacement, which moves its payments, or removed (press and hold). | Handled | Let the user retire or merge a card. |
| F8 | A RuPay credit card used through UPI | Read as credit card spending. | Handled |  |
| F9 | An account that isn't for personal spending (a business current account, a parent's account) | Its switch in Accounts & sources stops its rows counting. | Handled |  |
| F10 | A joint account where both holders use the app | Each phone logs the full payment as that person's own. | Handled | Not for now. One holder switches the account off (F9), or a rule splits its payments with a household group. |

## G. Balances and card limits

A balance is whatever the last SMS for that account said.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| G1 | A balance in the SMS | Kept for that account with its date. An older SMS arriving late can't overwrite a newer balance. | Handled |  |
| G2 | A credit card's "Avl Bal" or "Avl Limit" | Kept as limit left, never as a balance. | Handled |  |
| G3 | A FASTag, prepaid, forex or meal card balance in an SMS signed by your bank, with no card words or digits | A balance in an SMS that mentions FASTag, a tag, a wallet or a prepaid, forex, gift, meal or transit card never goes to a savings account, with or without digits, and its digits aren’t learnt as savings. | Handled | Never give a no-digits balance to a savings account when the SMS mentions FASTag, a tag, a wallet or a prepaid product. |
| G4 | A negative or overdrawn balance ("Bal: -Rs 500", "Bal Rs 500 Dr") | Read as negative: “Bal: -Rs 500”, “Bal -Rs 1,250”, “Rs 500 Dr”. A dash straight after the label (“Avl Bal-INR 12,000”) stays a separator. | Handled | Read the sign and Dr/Cr. |
| G5 | Two balances in one SMS (ledger and available; with and without a linked deposit) | The available balance wins, wherever it’s written. | Handled | Prefer "available". |
| G6 | You pay a card bill | Paying the card bill takes it off the card’s amount due, once per payment. | Handled | Take a paired bill payment off the due. |
| G7 | An account whose SMS carry no balance | Rolled forward from the rows logged on that account since the last SMS figure, as an estimate: the Pay screen says “about”. | Handled | Roll the balance forward from logged payments, marked as an estimate, until the next SMS gives a figure. The balance check in N3 needs this. |
| G8 | Cash in hand | ATM withdrawals add to it, cash deposits and typed cash spends take from it, and a cancelled withdrawal is taken back out. | Handled |  |

## H. Who was paid: names and categories

Known merchants are cleaned up and sorted well. The weak cases are payments with no usable name.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| H1 | A known merchant in any spelling: glued to a city or country, or behind a gateway (RZP\*, PAYTM\*) | Cleaned to one name with a category. | Handled |  |
| H2 | A name the SMS cut short ("BOMBAY BIRYA") | Finished from common last words. | Handled |  |
| H3 | Only an opaque UPI ID (a QR code ID, or a phone number ID) | Review offers Name this payee once for an opaque UPI ID, and the name is kept for that ID. | Handled | Let the user name it once, and keep that name for the ID. |
| H4 | No name at all ("Rs 450 debited from A/c XX1234. Ref 4321") | A nameless debit can be named once. The next is matched by account, amount and day of month. | Handled | Offer to name it once and match the next by account, amount and day of month. |
| H5 | The SMS writes your own UPI ID before the shop's | Your own UPI ID is never taken as the other side. | Handled | Skip any UPI ID that is yours when picking the name. |
| H6 | Only a gateway is named (RAZORPAY, BILLDESK, PAYU) | A gateway payment is asked about once, then remembered by gateway and amount. | Handled | Ask once. Remember by gateway and amount when it repeats. |
| H7 | One merchant, many kinds of spend (Amazon for shopping, Prime, groceries and bills; Google; Paytm) | The category suggestion follows that merchant’s own history, by amount. | Handled | Suggest from that merchant's history and the amount. |
| H8 | A person-run shop paid on a personal UPI ID (kirana, auto, house help) | Looks like a person. The category you pick in review is remembered for that name. | Handled |  |
| H9 | Two different payees with the same name | A rule learnt from a payment to a UPI ID applies to that UPI ID only, not to everyone with the same name. | Handled | Key rules on the UPI ID when there is one. |

## I. Your own money moving

This is the section your self-transfer question belongs to. Money that only moves between your own accounts, cards, wallets, cash and investments must count once, and as neither spending nor income.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| I1 | Bank-to-bank self-transfer the app can recognise: the SMS names two accounts it already knows as yours, or every UPI ID in it is yours, or it says "self transfer" or "own account" | Logged as a transfer, not spending or income. The debit and the credit are joined into one row when the amounts are equal and they are within three days. | Handled |  |
| I2 | Self-transfer the app can't recognise: the first one to a new account, or SMS that name only the payee (your own name) or digits it hasn't learnt | A debit and a credit of yours join into one transfer: by a shared reference, by the digits one names, or by the same amount between two of your accounts within two hours. Your profile name as the payee counts as your own account. | Handled | Pair a debit and a credit of the same amount on two of your accounts within a short window. Check the payee against your name. Ask once ("Is ••5555 yours?") and learn it. |
| I3 | One side is recognised and the other isn't (the debit names both accounts; the credit says only "NEFT from" and your name) | An unrecognised side joins an open transfer the other way of the same amount. | Handled | Join an unrecognised credit to an open transfer-out of the same amount within three days. |
| I4 | Both SMS carry the same UPI reference, RRN or UTR | The same reference on a debit and a credit of yours makes them one transfer. | Handled | The same reference on a debit and a credit, both on your accounts, is a self-transfer. This is the surest sign. |
| I5 | You mark a row "Between my own accounts" by hand | Marking a row Between my own accounts joins the other side and learns the account. | Handled | On that tap, find the other side, join them, and learn the account. |
| I6 | Credit card bill paid from your bank, with the card's "payment received" SMS | One row, counted once, not spending. Paid through CRED works too. | Handled |  |
| I7 | Card bill paid straight to the issuer ("to SBICARD", the issuer's UPI ID, through BillDesk) or through another app | A card bill paid to the issuer (SBICARD, a ccpay UPI ID) or through a gateway joins the card's payment received. | Handled | When the card's side arrives, look for a plain debit of the same amount within three days and join it. Know the issuers' payee names. |
| I8 | You pay someone else's card bill | Paying a card that isn’t one of yours asks: spending, or lent. | Handled | If the card isn't one of yours, ask: spending, or lent? |
| I9 | A UPI payment to CRED that isn't a card bill (rent, CRED store) | A CRED debit counts as a card bill only once a card’s payment received pairs with it. Otherwise it is asked about. | Handled | Treat a CRED debit as a card bill only when a card's "payment received" pairs with it. Otherwise ask. |
| I10 | Pay-later accounts (Simpl, LazyPay, Amazon or Flipkart Pay Later) | Pay-later repayments are treated as bill payments, like a credit card’s. | Handled | Treat a pay-later account like a credit card: repayments are bill payments. |
| I11 | FASTag | A FASTag load is a wallet top-up, so the recharge and the tolls aren’t both counted. | Handled | Treat FASTag as a wallet: the recharge moves money, the tolls are the spending. Or the reverse. Not both. |
| I12 | Wallets (Paytm, Amazon Pay, PhonePe, MobiKwik) | Each wallet can be set to count top-ups as spending, in Accounts & sources. | Handled | Let each wallet be set to "count top-ups as spending", the way UPI Lite already works. |
| I13 | UPI Lite | UPI Lite payment SMS are ignored, and a returned Lite balance comes off the top-up. | Handled | Take a returned Lite balance off the last top-up. Ignore Lite payment SMS. |
| I14 | A third party deposits cash into your account (a tenant, a customer) | Cash paid in with none of your own cash withdrawn before it is asked about. | Handled | Ask when the deposit doesn't follow one of your own ATM withdrawals. |
| I15 | Forex, gift and prepaid cards | Forex, gift and prepaid card loads are treated as wallet top-ups. | Handled | Treat as a wallet. |
| I16 | Investments going out: SIP, mutual funds, listed brokers, FD, RD, NPS, PPF, sweep | Not spending. Counted as saved, except a sweep. A SIP bill is ticked off. | Handled |  |
| I17 | Investments coming back (redemption, FD maturity, broker payout) | A transfer, not income. The gain inside it isn't income either. | Handled | Keep it as a transfer. Gains and tax stay out of the app. |
| I18 | Investments the list doesn't know: IPO application, crypto exchanges, digital gold apps, brokers such as Angel One, 5paisa and ICICI Direct | Wait in review as spending. | Partly | Extend the list and make it updatable from the server. |
| I19 | ATM cash, a card's cash advance, cash not dispensed, loans paid in, EMIs | Cash is cash in hand, not spending. A failed withdrawal is cancelled. A loan is not income. An EMI is a bill. | Handled |  |
| I20 | Short codes that misfire: RD, FD, MF, NSE, BSE, SIP as a whole word anywhere in the SMS | SIP, MF, FD, RD, NSE, BSE and similar count as investing only beside a deposit or fund word, or as the whole payee. "CAFE MG RD" is spending. | Handled | Count these only next to deposit or fund words, or as the payee. |
| I21 | A debit or a credit with the word "redeemed", "sweep" or "matur" in a shop or note | Words like sweep, redeemed and matured need a deposit or fund word beside them. Names that only mean investing (Zerodha, Groww, CAMS) count anywhere. | Handled | Same fix. |
| I22 | ATM cash you then spend | ATM cash counts as spent when it is withdrawn, under Cash. A cash spend typed later moves part of it to its category and adds nothing. | Handled | Count ATM cash as spent when it is withdrawn, under Cash. A cash spend typed later relabels part of it and adds nothing. |
| I23 | Card interest, late fees, bank charges, GST on them | Logged as fees. | Handled |  |
| I24 | Money sent to family (parents, spouse) | There is a Family category. It counts as spending. | Handled | Add a Family category. It counts as spending. |
| I25 | Meal cards and other money your employer loads | A meal card shows as its own prepaid account, so it can be switched off like any other. | Handled | Use the account switch that already exists (F9). Make sure a meal card shows up as its own account. |

## J. Money coming in

Not every credit is income. The app separates salary, refunds, paybacks, loans and your own money well; the misses are refunds with no "refund" word and credits that only look like income.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| J1 | Salary that says salary or payroll, or comes from the sender the plan remembers within 10% of the planned amount; a bonus from that sender | Logged as income. The plan's income is ticked off for the planned one. | Handled |  |
| J2 | Salary by NEFT with only the company's name, the first time | The row keeps the parsed parts (sender, digits, reference), so the first salary by NEFT can be learnt from the row itself. | Handled | Keep the sender on the row itself. |
| J3 | The word salary, sal, interest or cashback anywhere in a credit (a friend's UPI note saying "salary") | Salary, interest and cashback words don’t count from a person. Salary never counts in a UPI credit from someone’s VPA without NEFT, RTGS, IMPS or ACH: that goes to review. | Handled | Trust these words only in a bank-format SMS from a bank sender. |
| J4 | A refund that says refund or reversal | A refund row in review. It takes the category of the purchase (same shop, or same amount, in the last 120 days) and comes off spending once confirmed. | Handled |  |
| J5 | A refund with no such word, paid to a bank account ("credited from FLIPKART") | Money from a shop you paid lately, without the word refund, waits as a refund in that purchase’s category. | Handled | A credit from a shop you paid in the last 120 days should default to refund. |
| J6 | A refund that arrives in a later month than the purchase | Comes off the month it arrives in. | Handled | Keep counting it in the month it arrives. |
| J7 | A temporary dispute credit the bank later takes back ("temporary credit of Rs 4,999 reversed") | Money out: it cancels the dispute credit it takes back (that refund stops coming off spending). With more than one candidate it waits in review. | Handled | "Temporary credit reversed" is money out and should cancel the first refund. |
| J8 | Chargeback; cashback (to a bank account it's income, on a credit card it comes off spending); interest; dividends; income tax refund; money from abroad | Each logged as its own kind. | Handled |  |
| J9 | Money from a person | Waits in review. "Paid me back" is offered when they owe you in a group. A Lent item of the same amount from that person is marked returned without asking. | Handled |  |
| J10 | A friend pays back a different amount from the Lent item (part of it, or rounded) | A different amount from a friend on your Lent list is matched by the person, and the item goes down by that much. | Handled | Match by person and offer "part paid back". |
| J11 | The bank returns a failed payment | A returned payment with no name and more than one payment of that amount is asked about, then set against the one you pick. | Handled | With no name match and more than one candidate, ask. |
| J12 | A ₹1 test credit from a broker or app checking your account | A Re 1 credit that checks your account isn’t counted as money in. Its balance still counts. | Handled | Ignore credits under ₹2 that mention verification. |
| J13 | Your employer repays something you paid for work | Review has Reimbursement. It comes off spending in the category it repays, and isn’t income. | Handled | Add “Reimbursement” in review. It comes off spending the way a refund does. |
| J14 | Money sent to you by mistake, which you send back | Money that came by mistake and went back to the same person is asked about, and both cancel. | Handled | When the same amount goes back to the same sender within a week, offer to cancel both. |

## K. One payment, several messages

Self-transfers and card bills are in section I. This section is one payment told more than once, and two payments mistaken for one.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| K1 | The bank and a UPI app, or the bank and the biller's thank-you, both send an SMS for one payment | One row. Settled by the 12-digit reference when both have it; else different wording within five minutes with names that fit; a biller's thank-you within two days. | Handled |  |
| K2 | Two real payments of the same amount at one shop, minutes apart | Both kept, when the references differ or the wording is the same. | Handled |  |
| K3 | Two SMS for one payment, more than five minutes apart, with no shared reference | With senders passed, two SMS from different senders whose names fit count as one payment up to three hours apart. | Handled | Widen the window when the names match and the two come from different senders (needs A10). |
| K4 | A reference that isn't 12 digits (a NEFT UTR with letters, a 6-digit card approval code) | A reference is whatever follows Ref, RRN, UTR, Txn ID, approval code or UPI/, whatever its shape. | Handled | Read what follows Ref, RRN, UTR or Txn ID, whatever its shape. |
| K5 | A 12-digit number that isn't a reference (a loan account, a consumer number) on a fixed monthly payment | Only a labelled number is a reference, and a shared one means one payment only within three days: next month's bill with the same consumer number logs. | Handled | Use a reference only when it is labelled, and only within three days. |
| K6 | NEFT in two steps ("initiated", then "credited to beneficiary" hours later) | An “initiated” transfer with no debit is a notice and logs nothing. The later “credited to beneficiary” pairs with the debit by UTR, or by name within two days. | Handled | Treat "initiated" as a notice and wait for the debit, or pair by UTR. |
| K7 | A card payment whose final amount differs from the first SMS (a tip, fuel, a hotel) | A second card SMS at the same shop with a different amount, within three days, replaces the first amount. | Handled | Same card, same shop, within three days: replace the first amount. |
| K8 | You typed the payment in first, then the SMS comes | A typed row of the same amount absorbs the SMS only when the names fit. Otherwise the SMS is its own row. | Handled | Need the names to fit, or ask. |
| K9 | You deleted a row, and a later real payment has word-for-word the same SMS | Blocked for 120 days as "you deleted this before". | Partly | Same fix as A13: use arrival time. |

## L. Bills, EMIs, subscriptions and mandates

A payment that matches something you set up is ticked off without asking. Matching is by name and amount, for this month only.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| L1 | A bill you set up is paid (names fit, amount within 15%) | Ticked off. The row takes the bill's name and category, and the bill takes the new amount. | Handled |  |
| L2 | The bank's name for the biller differs from yours (you typed "Electricity") | Review offers it’s one of my bills. That ticks the bill and remembers the bank’s name, so next month’s ticks itself. | Handled | Offer "this is my Electricity bill" in review and remember the bank's name on the bill. |
| L3 | A bill that swings by more than 15% (summer electricity, a phone bill with roaming) | A named biller ticks its bill whatever the amount. | Handled | For a named biller, trust the name and drop the amount check. |
| L4 | The same bill paid twice in a month | The second isn't ticked and waits in review, which is right. | Handled |  |
| L5 | An EMI is debited | Matched by name, or by amount within 2% when the SMS is clearly an EMI. Ticked, and months left counts down. | Handled |  |
| L6 | Two EMIs of nearly the same amount, or an EMI whose amount moves (floating rate) | The loan’s digits are kept on the EMI after its first match. Later EMIs go by them, whatever the amount. | Handled | Remember the loan account digits on the EMI after the first match. |
| L7 | A subscription renews, at the old price or a new one | Matched by name. A new price is noted and kept. | Handled |  |
| L8 | Subscriptions billed through Apple or Google | A payment to Apple or Google is matched by amount among the subscriptions marked as billed through them. | Handled | Match by amount among the subscriptions marked as billed through Apple or Google. |
| L9 | UPI AutoPay end to end: set up, notice a day before, debit, failure, cancel | Only the debit is logged. | Handled |  |
| L10 | A ₹1 or ₹2 mandate check charge that is refunded | A mandate check charge and its refund cancel each other, however the refund is worded. | Handled | Cancel them against each other. |
| L11 | A bill, EMI or SIP that was ticked, then bounced or was returned | A bill or EMI payment that came back unticks it. | Handled | Untick it. |
| L12 | A new repeating payment you haven't set up; a subscription that stops renewing | Suggestions include rows still in review, and a subscription that stops renewing is flagged. | Handled | Include rows waiting in review. Flag a subscription after a missed cycle. |

## M. People, groups and settle-ups

A payment to or from a friend may be spending, a split, or a settle-up. The app asks, and suggests the likely answer.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| M1 | You pay a friend you owe in a group; a friend who owes you pays | Review offers "I paid them back" or "Paid me back". It becomes a settle-up, not spending or income. | Handled |  |
| M2 | Telling friends apart | By UPI ID first, then full name, then a first name only if one person has it. Two Rahuls are never mixed up. | Handled |  |
| M3 | A friend pays from an account in another name (a parent's, a spouse's, a business) or a new UPI ID | Review lets you pick the person once. They are known by that name or ID next time. | Handled | Let review pick the person, and remember that name or ID for them. |
| M4 | The amount isn't what's owed (rounded, part, or more) | A payment of more than what is owed settles the debt and asks what the rest was for. | Handled | When it is more than owed, ask what the rest was for. |
| M5 | One payment that is partly a settle-up and partly new spending | When someone pays more than they owe, what is owed is settled and the rest is asked about. A row still can’t be divided in any other way. | Handled | No general way to divide a row. When someone pays more than they owe, settle what is owed and log the rest as a payment (M4). |
| M6 | You pay for the group; a payment during a trip's dates | "Split" is offered with the suggested group or the trip. Your own shopping on a trip is one swipe to Personal. | Handled |  |
| M7 | A rule set to split with a group without asking | A rule that splits with a group leaves out whoever wasn’t there that day, and skips a bill someone already added. | Handled | Respect the dates each member was there. Warn on a same-amount expense in that group within a day. |
| M8 | You pay the whole bill and friends repay you outside any group | A friend’s repayment for a bill you paid outside any group can be set against that bill in review. | Handled | Offer "this repays..." in review, to set a credit against a recent payment. |
| M9 | You lend or borrow, and the same amount comes back or goes back | A Lent item is matched by person and amount and closed without asking. | Handled |  |

## N. Payments that send no SMS

This is the largest risk to the product. The app reads SMS only; the email action was removed in the 15 December round.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| N1 | Small payments from January 2027. HDFC stops SMS for UPI payments of ₹500 or less on 1 January. ICICI stops SMS for all electronic transactions of ₹500 or less on 7 January. Canara will SMS only above ₹200 out and ₹500 in. All three keep emailing every transaction ([Gizbot, December 2026](https://www.gizbot.com/news/hdfc-icici-canara-bank-stop-sms-alerts-upi-payments-rs-500-january-2027-130341.html)). HDFC has skipped UPI debits up to ₹100 since June 2024 ([Business Standard](https://www.business-standard.com/finance/personal-finance/hdfc-bank-to-stop-sms-alerts-for-upi-payments-up-to-rs-100-check-details-124052901252_1.html)). | Never seen. For most people that is most of their daily payments: chai, autos, groceries, food orders. | Partly | Decided 17 December 2026: bank SMS stays the only automatic capture; alert emails are not coming back. Built: a “Log a payment” control (Control Center, Lock Screen, Action button) that opens Add in one tap, beside the Home Screen widget. Longer term: statement import or Account Aggregator. |
| N2 | SMS that never reach this iPhone: the bank's number is on another phone, SMS alerts are off or email-only, roaming without SMS, a full inbox, a SIM or number change | Never seen. | Gap | Same as N1, plus import for back-filling (A24). |
| N3 | The app can't tell that some payments are missing | Each SMS balance is compared with the last one plus and minus what was logged since. A difference is offered in review as “Money out not logged” or “Money in not logged” on that account. It stands aside when a row can’t be tied to one account, and a late payment SMS dated in the window takes the offered row’s place. | Handled | Check balances: when an SMS gives a balance, compare it with the last balance plus and minus what was logged since. A difference is money the app didn't see. Say so and offer to add it. |
| N4 | A card hold that is charged later with no second SMS (hotels, fuel, cabs) | A card hold is kept out of review until its charge comes and takes its place. With no charge in three days, it asks. | Handled | Keep a hold as a pending row that a later debit confirms, or that asks after a few days. |
| N5 | Charges and credits the bank doesn't always text: quarterly SMS charges, card annual fees, small interest, standing instructions | Caught by the balance check (N3) at the next SMS with a balance, and offered in review. | Handled | The balance check in N3 catches them. |
| N6 | Refunds as store credit; spends from a wallet or gift balance | No SMS, so not seen (see I12). | Gap | Quick add, and the wallet setting in I12. |

## O. Several phones, sync, offline and account changes

A logged payment is a new record with its own ID, so it rarely collides. The risks are in the shared records and in what lives only on one phone.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| O1 | No network when the SMS arrives | The SMS is queued first and logged on this phone's saved copy without asking the server. It goes up when you're back online. | Handled | Fix A3. |
| O2 | A save is interrupted or the server is down | Kept on the phone and sent with the next save. A retry reuses its key, so nothing is applied twice. | Handled |  |
| O3 | Two devices change the same record | Settings and the plan are merged field by field on a conflict, so each phone’s change is kept. | Handled | Merge these two records field by field. |
| O4 | The server refuses one record in a save | The server skips only the record it can’t take, applies the rest, and lists which was skipped and why. | Handled | Refuse only the bad record. |
| O5 | A new phone, a reinstall, or signing out and in | Payments come back from the server. Lost: the Shortcuts automations (the app can't tell until it shows Quiet), the memory of the last 60 SMS payments used to spot a second SMS in other words, and any SMS waiting at sign-out. | Partly | On first launch on a new phone, walk through setup again and send a test SMS check. |
| O6 | Signed out for a long time while SMS keep arriving | Past 200 waiting SMS the oldest are dropped, and the next sign-in says how many were lost and from which dates. | Handled | At the next sign-in, say how many were lost and from which dates. |
| O7 | Two accounts merged into one | Merging combines both account lists, their balances and the deleted SMS. The kept account's plan stays. | Handled | Combine the two account lists and their balances. Keep the kept account’s plan. |
| O8 | The month changes while the app is open, or after months unopened | Reloads, sets bills and EMIs back to unpaid, and re-bases the months. | Handled |  |
| O9 | Thousands of rows after a few years | Every background SMS loads the account before logging. How long that takes on a large account is unknown. | Check on iPhone | Measure a cold background run with 5,000 rows on an older iPhone. |
| O10 | An app update improves the reading of SMS | Old rows aren't read again, because the SMS text isn't kept. | Handled | Don’t keep the SMS text. Keeping the parsed parts on the row (P2) covers what matters. |

## P. Review, rules and learning

Review is where the app asks instead of guessing. Two things weaken it: nothing counts until you answer, and part of what an answer should teach is lost.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| P1 | You don't open the app for a week | A plain payment is counted as personal as soon as it is logged. It stays in To review, and review can change it. | Handled | Count a payment as personal as soon as it is logged. Review then changes it. |
| P2 | What review should teach, once the app has reloaded | Rows keep the parsed parts (the other side’s name or UPI ID, the digits, the reference), never the SMS text, so review still teaches after a reload. | Handled | Keep the parsed parts on the row: the other side's UPI ID or name, the account digits, the reference. Not the SMS text, so the privacy promise holds. |
| P3 | You pick a category for a named merchant in review | Saved as a rule. The next payment there gets the category. | Handled |  |
| P4 | Rule matching | Whole words in order ("ola" matches Ola Cabs, not Coca Cola). The first rule that fits wins, and a newly learnt rule goes first. | Handled |  |
| P5 | You change your mind later | Any row can be changed to spending, money in, refund, between my accounts or cash. | Handled |  |
| P6 | You swipe a row away in review | Not logged, and the same SMS won't bring it back. Undo is offered. | Handled |  |
| P7 | "Clear review inbox" in Settings | Clearing the review inbox keeps counted payments, removes the rest, and offers Undo. | Handled | Offer undo, or archive instead of delete. |
| P8 | You review late | A settle-up made from a payment is dated when the money moved. A payment dated last month ticks last month’s bill (E5), and a review answer can fire a budget warning (S15). | Handled | Use the payment's own date for the first two. |
| P9 | A bank changes how it words its SMS | The word lists come from the server with a version. The app keeps them for offline use, and a pattern that doesn’t compile is skipped. | Handled | Deliver the word lists from the server with a version number. |
| P10 | A format stops being read | Unread SMS are counted by bank and reason, never the text. A jump for one bank raises the alert Bank SMS going unread. | Handled | Count unread SMS by bank and reason, never the text. Alert on a jump. |
| P11 | A user wants to report an SMS that was read wrong | No route, because the text never leaves the phone. | Handled | Won’t build. Decided 18 Dec 2026: no SMS leaves the iPhone, not even one the user chooses to send. The opt-in report was built, then removed with its server table. Unread SMS are still counted by bank and reason (P10). |

## Q. Trust, privacy and abuse

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| Q1 | Where the SMS text goes | It stays on the phone. Only a fingerprint of it is synced. The capture logs don't contain it. | Handled |  |
| Q2 | What the app says about privacy | The READMEs and the privacy page say your SMS never leave your iPhone, and that the payments they describe do sync. | Handled | Say "your SMS never leave your iPhone" and nothing wider. |
| Q3 | Someone texts you a made-up bank alert | With the sender passed, a made-up alert from a person waits in review flagged, and can’t add an account, overwrite a balance, tick a bill or log income. | Handled | The sender check closes all of these. |
| Q4 | OTP messages | Any SMS with Rs, INR or A/c is handed to the app, OTPs included. They are dropped and nothing is stored. | Handled |  |
| Q5 | Review notifications on the lock screen | They show the shop and the amount. Settings has "Hide amounts"; whether it also covers notifications needs a look. | Check on iPhone |  |
| Q6 | Server logs for pushes | Push logs carry ids only. | Handled | Log IDs only. |
| Q7 | Signing out with SMS still waiting | The waiting SMS are cleared, so they can't be logged into the next account on that phone. | Handled |  |

## R. Groups tab, next to Splitwise and Splitkaro

The core is already at Splitwise’s level (R26). These rows are what a Splitwise or Splitkaro user would look for and not find, then the group edge cases. The feature lists come from the two apps’ App Store pages ([Splitwise](https://apps.apple.com/us/app/splitwise/id458023433), [Splitkaro](https://apps.apple.com/us/app/-/id1573115695)). In this section Gap means the feature isn’t there.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| R1 | A friend on Android, or with no app at all | The app is iPhone only. That friend can only be typed in as “Someone else” on one expense at a time: they can’t see balances, add an expense or confirm a settle-up. The invite link shows them a page with the group’s name and a button to open the app. Splitwise works on phones and the web. | Gap | First, a read-only web page of the group behind the invite link (balances, expenses, a pay-by-UPI button). Then Android. |
| R2 | An expense with one friend, outside any group | Not possible; you need a two-person group. The Lent list is separate and the friend never sees it. | Gap | A one-to-one ledger per person, made the first time you split with them. |
| R3 | Comments on an expense; a group chat | Neither. An expense has one note, written by whoever added it. | Gap | Comments on an expense, with a push. Skip chat unless people ask. |
| R4 | A group expense that repeats (rent, Wi-Fi, the maid) | An expense can repeat monthly. It is added on its day with the same split. | Handled | “Repeat monthly” on an expense, added on its day with the same split. |
| R5 | Restoring a deleted expense or group | Deleted expenses and groups can be restored for 30 days. | Handled | “Deleted” list per group with Restore, for 30 days. |
| R6 | Seeing who added, edited or deleted what | A group shows its history of who added, edited or deleted what. | Handled | Show the server’s activity list in the group, and the edit history on an expense. |
| R7 | Searching or filtering a group’s expenses | A group’s expenses can be searched and filtered. | Handled | Search by name, person, category and amount. |
| R8 | Recording a payment between two other members | Any member can record a payment between two other members. | Handled | Let any member record it; the push already says who added it. |
| R9 | Seeing other people’s changes as they happen | A group refreshes when its push arrives, and has pull to refresh. | Handled | Refresh the group when its push arrives, and add pull to refresh. |
| R10 | Moving over from Splitwise | A group can be imported from Splitwise’s CSV export, with its people, expenses and balances. | Handled | Import Splitwise’s CSV export: members, expenses and balances. |
| R11 | Bills from Swiggy, Zomato, Blinkit or Zepto, split by item | You can split by item and scan a receipt. Nothing is fetched from those apps, which is Splitkaro’s main feature. | Partly | Read the items from a screenshot of the order page. Fetching from the apps needs their email receipts. |
| R12 | Reminding people who owe you | A reminder is a message you send yourself through WhatsApp or the share sheet. The server’s scheduled reminders cover bills and EMIs, not debts. | Partly | A weekly push to members with the app who owe, with a per-group off switch. |
| R13 | A default split that isn’t equal (a couple at 60/40) | A group remembers its split percentages or shares. | Handled | Remember the percentages or shares per group. |
| R14 | Expenses in another currency | You type the amount and the rate. It is stored in rupees, and balances are always in rupees. | Partly | Fill the day’s rate. Rupee-only balances are fine for now. |
| R15 | Adding people | Only people you have already shared a group with can be added directly. Anyone else joins by the invite link, or is typed in as “Someone else” on a single expense. No contacts picker, and no match by phone number when a friend joins later. | Partly | Pick from contacts, and link by phone number when they sign up. |
| R16 | The same person in a group twice | A friend who opens the invite and joins as someone new, without claiming their name, becomes a second member. The two can’t be merged. | Gap | “These are the same person”, moving expenses and balances to one. |
| R17 | The owner deletes a group that still has balances | Deleting a group shows its open balances and asks first. It stays restorable for 30 days. | Handled | Show the open balances and ask. Keep it restorable (R5). |
| R18 | An invite link that travels | Joining stays open. The group gets a push when someone joins, and the owner can undo a claim, which gives the place back its name and removes the group’s link. | Handled | Keep joining open. Push the owner each time a name is claimed, and let the owner undo the claim. |
| R19 | A settle-up recorded without the money moving | A settle-up that the bank SMS matches is marked confirmed by bank. Only the payer or the payee can set it. | Handled | When the bank SMS matches, mark it “confirmed by bank”. Only this app can do that. |
| R20 | Group notifications | One group’s notifications can be muted. | Handled | Mute per group. |
| R21 | Two people add the same bill | Splitting an SMS payment checks for the same bill already in the group. | Handled | Check SMS splits too. |
| R22 | Two people edit one expense at the same moment | The second is refused and sees the first person’s version. | Handled |  |
| R23 | An expense added offline | Saved on the phone with its own ID and sent later. A retry can’t add it twice. | Handled |  |
| R24 | Leaving or removing someone; a deleted account; the owner leaving | Nobody leaves until settled. A deleted account stays as a name so balances hold. Ownership passes to the longest-standing member with the app. | Handled |  |
| R25 | Rounding | Whole rupees. ₹100 among three is 34, 33, 33, and the server checks every split adds up. | Handled |  |
| R26 | What already matches | Shared groups by link or QR; guests on an expense who can claim their name later; equal, exact, percent, shares and item splits; several payers; simplify debts; settle by UPI app or cash for any amount; balances per group and per person, with “settle everything”; receipts; CSV export; pushes; trip mode, budget and kitty. | Handled |  |

## S. Goals & plans tab: the money plan

The plan’s sums are sound. What is missing is the follow-through: several choices are saved and then nothing acts on them, and the plan runs on planned figures where real ones are known.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| S1 | Income that isn’t monthly | Quarterly, yearly and fortnightly income is counted in the months it lands. | Handled | Add them, counted in the month they arrive. |
| S2 | Income that differs from the plan (a late or short salary, unpaid leave, a raise) | Bucket targets and safe to spend use the planned figure. A credit more than 10% away from it is logged as income but doesn’t tick or change the plan. | Partly | Once this month’s income has arrived, use what arrived. After two months at a new figure, offer to update the plan. |
| S3 | Starting the plan in the middle of a month | A plan started mid-month scales its first month’s spending targets. | Handled | Mark the first month as partial, or scale the targets. |
| S4 | A pay cycle that isn’t the calendar month | Calendar months only (E9). | Handled | Not for now. The rule in E9 covers the common case. |
| S5 | Payments waiting in review | Payments waiting in review count in safe to spend straight away. | Handled | Count them straight away. |
| S6 | A bill, EMI or subscription whose day has passed unpaid | An unpaid bill or EMI stays in still due and in safe to spend past its day, shown as overdue, until it is paid or skipped for the month. | Handled | Keep it counted until it is paid or skipped, and show it as overdue. |
| S7 | You have overspent | The amount over the plan is shown beside safe to spend. | Handled | Show the amount over. |
| S8 | You paid a bill for the group | What friends owe you is shown beside safe to spend, and isn’t subtracted. | Handled | Show “you’re owed” beside safe to spend. Don’t subtract it. |
| S9 | Fixed costs early in the month | Buckets pace everyday spending only. Before the 5th, the month-end estimate runs at last month’s pace. | Handled | Pace everyday spending only. Before day 5, use last month’s pace. |
| S10 | A bill that is quarterly, yearly or one-off | Quarterly, Yearly and Once bills are due only in their own months. A paid one-off ends at the month’s end. | Handled | Due only in its own months. A one-off bill ends when paid. |
| S11 | A subscription that renews yearly | A subscription can renew yearly, keeping its month, and is offered as a sinking fund. | Handled | Add yearly renewals and feed them into sinking funds (S20). |
| S12 | A bill paid before its month (paid on the 30th, due on the 2nd) | It ticks this month’s bill if that is still open. Next month’s shows as unpaid. | Partly | Within five days of month end, ask which month it is for. |
| S13 | You tick an EMI as paid, and the bank SMS comes later | An EMI ticked by hand takes its later bank SMS, anywhere in the month. | Handled | Match an EMI’s SMS to a hand-ticked EMI anywhere in the month. |
| S14 | Loans | An EMI is an amount, a day and months left. No interest, no amount outstanding, no part-prepayment, no rate change. Card debt you carry and pay-later dues aren’t loans here. | Partly | Add the amount outstanding and the rate. Let a prepayment shorten the months. |
| S15 | Budget warnings | Budget warnings are checked whenever a review answer, a category change or a group expense raises a category’s total. | Handled | Check whenever a category’s total changes. |
| S16 | Category budgets and plan buckets side by side | Category budgets are kept inside their bucket. | Handled | The bucket is the limit. Category budgets become optional limits inside a bucket and must fit within it. |
| S17 | Money left unspent at month end | Last month’s leftover can be rolled over or sent to a goal. | Handled | A month-end step: roll over, or send to a goal. |
| S18 | Envelopes: “when empty” and “leftover” | Both choices act: leftovers roll over or go to savings, and an empty envelope warns or borrows from the fullest one. | Handled | Act on them, or remove the questions. |
| S19 | Save first | The payday reminder’s Add to goals button, and a Payday card, add the month’s amounts to the picked goals once. Opened from a link, it asks first. | Handled | A payday reminder that adds to the chosen goals with one tap. |
| S20 | Sinking funds | A sinking fund has a balance you put aside into, drawn on when its bill is paid. Yearly bills and subscriptions are offered as funds. | Handled | Give each fund a balance, and tie it to its bill. |
| S21 | Debt payoff | It orders loans by snowball or avalanche and gives a debt-free month. Interest isn’t modelled, so it can’t show what the extra saves. The extra isn’t tracked as paid, and a prepayment doesn’t shorten the EMI. | Partly | Needs S14 first. |
| S22 | Uneven income | Plans on a base income, suggested from your leanest logged month, with a buffer goal. | Handled |  |
| S23 | Yours, mine, ours | The shared pot lives in your account only. Your partner can’t see it or their part of it. | Partly | Share the pot through the group it is tied to. |
| S24 | A plan with several savings buckets | Everything saved this month is counted in the first one. The others stay empty. | Partly | Let a goal or a SIP belong to a bucket. |
| S25 | What counts as saved | A transfer to your own account can be marked as saving. | Handled | Let a transfer between your accounts be marked as saving. |
| S26 | Categories | Thirteen fixed ones: Family was added (I24). Rent, EMIs, insurance and utilities are still all Bills. Nothing for education or house help, and no custom ones. | Partly | Add Rent, Loans, Insurance, Family, Education and House help. Custom categories later. |
| S27 | Plan and goal alerts | Plan and goal alerts are sent, each behind its switch: the payday reminder, a bucket ahead of pace, and a goal behind on the 20th. | Handled | Send them, or hide the switches. |
| S28 | Percentages and rounding | Buckets must add up to 100%. A plan made from rupee amounts is turned into whole percentages that add up to 100. | Handled |  |
| S29 | A new month | Bills and EMIs are unpaid again, incomes are still to come, a one-month income is dropped, and saved this month is cleared. A finished loan stays paid. | Handled |  |
| S30 | Changing or turning off the plan | Each kind of plan keeps its own answers when you switch. Budgets, goals and bills stay. | Handled |  |
| S31 | One payment across buckets; refunds | A split payment’s parts go by their own category, any payment can be moved to another bucket by hand, and a refund comes off its bucket. | Handled |  |

## T. Goals & plans tab: goals

A goal today is a number you add to. It isn’t tied to any real money, and it can only go up.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| T1 | A goal with a target and an optional date | With a date it shows what to add each month and whether this month is covered. It shows Reached at the target. | Handled |  |
| T2 | What “saved” means | A goal can be tied to a bill, a SIP or a rule, so its bank SMS fills the goal. Typed amounts stay, marked self-reported. | Handled | Let a goal be tied to a SIP, an RD or a bill, so its SMS fills the goal. Typed amounts stay, marked as self-reported. |
| T3 | Taking money out, or fixing a wrong amount | Money can be taken out of a goal, and an entry can be deleted. | Handled | Take out, and delete an entry. |
| T4 | When each amount was added | Each amount added to a goal is dated. | Handled | Date each entry. |
| T5 | A SIP or RD meant for a goal | A bill, a SIP or a rule can feed a goal from its bank SMS. | Handled | Let a bill, SIP or rule feed a goal. |
| T6 | A goal with no date | No monthly figure. Grow lists it as undated and asks for a date. | Handled |  |
| T7 | The date passes before the goal is reached | A goal past its date says it is overdue and offers a new date. | Handled | Say it is overdue and offer a new date. |
| T8 | A goal years away | What’s left divided by the months, with no growth or inflation assumption. A plain reminder says to revisit the target. | Handled | Done. |
| T9 | The emergency fund | A goal has an emergency-fund switch. | Handled | A switch on the goal. |
| T10 | A group goal | It is stored in your account only. Other members don’t see it and can’t add to it. The screen can show other people’s amounts, but only yours are ever recorded. | Gap | Store it with the group on the server, like an expense. |
| T11 | A goal falls behind | A goal behind for the month is nudged on the 20th, behind its switch (S27). | Handled | A monthly nudge when this month isn’t covered. |
| T12 | A finished goal | A reached goal offers two endings: I spent it, and Keep saving. | Handled | Offer two endings: “I spent it”, which archives the goal, and “Keep saving”, which raises the target. |
| T13 | Deleting a goal | Deleting a goal asks first, and takes its amounts for this month out of saved this month. | Handled | Remove those entries too, or archive instead of delete. |
| T14 | Several goals at once | Grow groups goals by when their money is needed. Goals due the same month keep the plan’s ranking order, and the ranking still orders the money plan. | Handled | Done. |

## U. Goals & plans tab: Grow

Grow shows where you stand: the basics, what you keep each month, goals by when their money is needed, and holdings by type. It never says where money should go.

| ID | Scenario | What happens today | Status | What to do |
| --- | --- | --- | --- | --- |
| U1 | What the tab gives | Grow shows three basics first: a cushion of six months of costs, costly interest (18% a year or more), and health and term cover. Then what you keep each month, each dated goal by when its money is needed, and holdings by type as you gave them, under a notice that this is general information, not advice. | Handled | Done. |
| U2 | No money plan yet | Grow works without a money plan: it reads the financial picture. There is no typed monthly amount. | Handled | Done. |
| U3 | A month where you saved less than planned | Grow shows what you actually keep each month, and how steady it has been across your logged months. | Handled | Done. |
| U4 | What you actually invested | Dropped. Grow never splits money between asset types, so there is no planned mix to compare with what you invested. | Handled | Done. |
| U5 | What you already hold | Holdings by type are shown as you gave them, as information. Nothing is worked out from them, and new money isn’t steered anywhere. | Handled | Done. |
| U6 | What it adds up to | Dropped. Grow makes no projection and predicts no returns, and Wren’s server prompt forbids return predictions. | Handled | Done. |
| U7 | Tax | Grow stays out of tax. Its notice says it is general information, not advice. | Handled | Done. |
| U8 | Age not set | Grow doesn’t ask for age. Nothing on the screen depends on it. | Handled | Done. |
| U9 | The emergency fund figure | The cushion is a basic: six months of costs, checked against your balances. When the data can’t tell, Grow asks, and the answer carries a “You said” label. | Handled | Done. |
| U10 | Costly debt | Costly interest (18% a year or more) is a basic, worked out from loan rates and card dues that carry over. When the data can’t tell, Grow asks and labels the answer “You said”. | Handled | Done. |
| U11 | Several dated goals | Each dated goal is listed by when its money is needed, with a band label: under 3 years “Keep it safe”, 3 to 7 years “Part safe, part growth”, 7 years or more “Room to grow”. Nothing is funded in rank order. | Handled | Done. |
| U12 | Goals need more than there is; a group goal | “Your goals need…” totals your shares against what you keep, so a shortfall shows. A group goal shows the group’s monthly figure and your share: “₹X a month between N of you · your share ₹Y”. | Handled | Done. |
| U13 | Life changes | The basics are rechecked yearly, or after a new EMI appears. | Handled | Done. |
| U14 | Insurance | Health and term cover are a basic. Term cover is stored in the financial picture, and older app versions that save the picture without it no longer wipe it. | Handled | Done. |
| U15 | Idle cash | Dropped. Grow gives no idle-cash note, because it doesn’t steer money. | Handled | Done. |
| U16 | Acting on the plan | Nothing to tap. No SIP set-up and no partner links. | Handled | Not for now. Naming a product or setting up a SIP needs legal advice first. |
| U17 | Guard rails | Replaced by the three time bands on each dated goal. There is no risk level or age cap, and old Invest answers still load. | Handled | Done. |

## V. The financial picture: one source for both plans

This section is a proposal, not a list of edge cases. Today the app has no financial picture of the user: no holdings, no net worth, no view of what they own against what they owe. The money plan and the Invest plan are built from a few typed numbers and quiz answers. The proposal is to build the picture first, from what the app already knows, and have both plans read from it. A question is asked only when the data can’t answer it.

### What the picture holds

| Part | Where it comes from | In the app today |
| --- | --- | --- |
| Income by source, and how steady it is | Credits logged over the last six months, by kind | Logged, and used only by the uneven-income plan |
| Fixed costs | Bills, EMIs, subscriptions and monthly entries | Kept, and not used to set the plan |
| Everyday spending by category | Logged payments, including rows waiting in review | Used for the split suggestion and envelopes; waiting rows are left out |
| Real saving rate | Income minus spending, checked against investment payments seen | Not worked out |
| Cash: bank balances and cash in hand | Balances in SMS, each with its date | Kept per account; not used by either plan |
| Card debt | Card dues, minimum due and finance charges from SMS | Kept per card; not used by either plan |
| Loans | Asked once per loan: amount outstanding and rate. Months left is already there | Only the EMI amount and months left |
| What you hold: mutual funds, shares, FDs and RDs, PF, PPF and NPS, gold | Asked once as rough amounts by type. Later, a statement import | Nothing. Only the outgoing payments are logged |
| Monthly investing | SIPs and investment payments seen in SMS, sorted by type | Logged as “saved or invested”, not sorted by type |
| Money owed to you and by you | Group balances and the Lent list | Kept; not counted anywhere else |
| Goals | Target, date and what is saved | Kept; saved is a typed number (T2) |
| Insurance | Premiums seen in SMS as a hint; confirmed by asking | A yes-or-no quiz answer |
| Age, dependents, horizon, reaction to a fall | Asked. No data can tell | Asked |

Net worth is then cash, holdings and money owed to you, minus card debt, loans and money you owe.

### Rules for every figure

- Each figure is marked **known** (an SMS or the user said so), **estimated** (worked out) or **asked**, with the date it was last true.
- The user can correct any figure. A correction wins over what the app works out, and is remembered.
- SMS data is partial: balances go stale and small payments will send no SMS (N1). An estimate must look like an estimate.
- The picture is worked out again each month. Holdings are asked again every six months, or after a large investment payment.
- Holdings are new and sensitive data. The privacy policy must say they are stored.

### The money plan, built on the picture

| Step | Today | With the picture |
| --- | --- | --- |
| Income | Salary found in SMS, plus what you type | Each source at its average over the last three to six months. If it varies a lot, say so and suggest the uneven-income plan |
| Which kind of plan | All ten kinds shown the same way | Recommend one: debt payoff when card debt is carried or EMIs are heavy, uneven income when credits vary, the shared plan when there is a household group, otherwise split by percent |
| The split | The ready-made split nearest to your last three months | Needs can’t go below real fixed costs plus the usual essentials. Savings start at the real saving rate, nudged up. Warn when a ready-made split doesn’t fit |
| Envelopes and budgets | Average spend per category | The same, with waiting rows counted and one-off spikes left out |
| How much to save (save first, no-budget, Kakeibo) | A flat 20% or 15% of income | The real saving rate, nudged up |
| Sinking funds | A fixed list of ideas with fixed amounts | Yearly and quarterly bills, and what was really paid in those months last year (needs S10) |
| Debt payoff | EMIs, with every rate assumed to be 14% | The amount outstanding and the rate of each loan, with carried card debt included |

### Grow’s questions, built on the picture

Grow asks about four basics. Each is worked out from the picture where it can be, and asked only when it can’t.

| Question | Where the answer comes from |
| --- | --- |
| Emergency cushion | Balances against six months of costs. Asked when balances are missing |
| Costly debt | Loan rates and card dues that carry over; costly means 18% a year or more. Asked when the data can’t tell |
| Health cover | Asked |
| Term cover | Asked, and stored in the picture. Older app versions that save the picture without it no longer wipe it |

An asked answer carries a “You said” label. The basics are rechecked yearly, or after a new EMI.

### The Grow screen

- The three basics come first: the cushion, costly interest, and health and term cover. Unfinished ones lead the screen but don’t hide the rest.
- Then what you keep each month, and how steady it has been across logged months.
- Then each dated goal by when its money is needed: under 3 years “Keep it safe”, 3 to 7 years “Part safe, part growth”, 7 years or more “Room to grow”. A group goal shows the group’s monthly figure and your share.
- Then holdings by type, as you gave them. Nothing is worked out from them.
- It never splits money between asset types, names a fund or product, predicts returns or projects growth. It works without a money plan, and old Invest answers still load.

### Order to build it

1. Work the picture out from data the app already has, and show it on one screen.
2. Ask only Grow’s four basics questions (cushion, costly debt, health cover, term cover). Holdings by type are an optional card.
3. Switch both plans to read from the picture.
4. Later: a statement import for holdings.

## What to fix first

Most of both lists below was built on 17 and 18 December 2026. The rows still open are named at the top of this doc.

1. **Small payments with no SMS (N1, N3).** Bring the email action back and add the balance check. HDFC's change starts on 1 January 2027.
2. **Never lose an SMS (A3, A4, A5, A7).** Write it to disk before anything else, log from the phone's own copy, and don't renew the session in the background.
3. **Pass the sender to the app (A10, A11, F3, K3, Q3).** One optional input closes fake alerts, promotions, and several duplicate and bank-detection cases.
4. **Count your own money once (I2 to I5, I7, I10, I11).** Pair by reference and amount, check the payee against your name, and treat card issuers, pay-later accounts and FASTag as your own.
5. **Stop the silent wrong answers (B12, D7, D8, F5, G3, I20, J7, K5).** Each of these logs something wrong without sending it to review.
6. **Keep what review teaches (P2).** Store the parsed parts on the row.
7. **See breakage early (A9, P9, P10).** Count unread SMS by bank, and deliver the word lists from the server.
8. **Count payments as soon as they are logged (P1).**

Eight rows need an iPhone, not code reading: A5, A6, A14, A17, A21, A22, O9 and Q5.

For the Groups tab and the Goals & plans tab, in this order:

1. **A web page of the group for friends without an iPhone (R1).** Without it, most groups in India will have members who can’t see anything.
2. **Alerts that fire (S15, S27).** Budget warnings almost never trigger, and plan and goal alerts aren’t sent at all.
3. **Bills that aren’t monthly, and overdue ones (S6, S10, S11).** Both make safe to spend wrong.
4. **Goals tied to real money that can also go down (T2, T3, T5).**
5. **Choices that are saved and do nothing (S18, S19, S20).** Act on them or remove the questions.
6. **The rest of Splitwise (R2, R4 to R7, R10).** One-to-one expenses, repeating expenses, restore, history, search and import.
7. **Grow: done on 18 December 2026 (U4 dropped; U5 shows holdings as information).**
