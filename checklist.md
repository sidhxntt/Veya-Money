I'll go back through the code line by line for anything the list missed, and settle the cases marked "not checked yet" before giving you a final list.

Confirmed: alerts that arrive while the app is closed are lost. That's the most common case, so it goes at the top. Now a few more wordings through the port:

I've settled the open questions and found more cases. I'll write the final list to a scratch file first, so I can count it exactly.

I re-checked the whole path again, this time including what happens when the app isn't open, Review, rules, balances, linking and screenshots. I ran about 80 more example alerts and screenshots through the Python port of the app's reader. The examples are written in the usual Indian bank style; they aren't copies of any bank's current messages.

The final list has **144 cases: 19 handled, 30 partly, 87 wrong, and 8 I can only settle on a real iPhone.** The most serious new one is A1: **an alert that arrives while the app is closed is lost**, and that's when most alerts arrive. I confirmed it in the code: nothing loads your data or saves the payment until the app is opened, and opening it then replaces what was logged.

**Key:** ✓ handled today · ~ partly · ✗ wrong today · ? only checkable on an iPhone

## A. Getting the alert into the app
- A1 ✗ **App closed when the alert arrives** (the usual case). Shortcuts runs the action before your data has loaded, so the payment is never saved and disappears the next time the app opens.
- A2 ✗ **Signed out, or onboarding not finished**: same as A1, the alert is lost.
- A3 ~ **App still in memory but in the background**: the alert is logged, but the save waits 0.7 seconds and iOS may suspend the app before it's sent.
- A4 ✗ **Some alerts never arrive.** The automation only fires on "debited", "credited" or "spent", so alerts worded "sent", "paid", "deducted", "charged", "withdrawn" or "transferred" never reach the app.
- A5 ? **"Run immediately" is off** in the automation, so every alert waits for a tap.
- A6 ? **A long alert delivered as two SMS parts.**
- A7 ✗ **Banks that alert only by app notification or WhatsApp**, with no SMS.
- A8 ✗ **Email alerts in Gmail or Outlook.** The iOS email automation only sees accounts in Apple's Mail app.
- A9 ~ **Email logging is off by default**, so email alerts are turned away until you switch it on.
- A10 ✓ The same alert by SMS and by email, pasted twice, or sent twice because two automations matched it.
- A11 ~ **Two iPhones both running the automation** can each log it before either syncs.
- A12 ~ **Offline when it arrives**: kept on the phone and sent later, but only if the app had loaded (see A1).
- A13 ✓ A capture source switched off, or Paste tapped with nothing copied.
- A14 ? **The Shortcuts reply** ("Swiggy ₹450 logged") may show on the lock screen.

## B. Reading the amount
- B1 ✓ ₹, Rs, Rs., INR and Indian commas (Rs.1,00,000), "Rs.450/-", "INR450".
- B2 ✗ **No currency sign** ("debited for 450.00").
- B3 ✗ **Currency after the number** ("450.00 INR").
- B4 ✗ **"lakh" or "crore" in words**: "Rs 1.5 lakh" becomes ₹2.
- B5 ✗ **Balance written before the amount** ("Avl Bal Rs 12,000. Rs 450 debited"): the whole alert is ignored.
- B6 ✗ **A merchant name ending in "rs" plus digits, before the amount**: "Paid to CARS24 Rs 5000" is read as ₹24.
- B7 ✗ **An amount in parts**: "Rs 450 + Rs 50 tip" is logged as ₹450.
- B8 ✗ **Foreign currency** ("USD 12.99 spent") is ignored, and so is the forex markup fee that follows.
- B9 ~ **Paise are rounded** to whole rupees.
- B10 ✓ Available balance and available limit aren't taken as the amount; ₹0 and Re 1 checks are ignored.

## C. Money in or money out (whichever word comes first wins)
- C1 ✓ Plain wording: "debited", "spent", "credited", "received".
- C2 ✗ **Money in read as money out**: "Rs 500 transferred to your A/c by Rahul", "Rahul has sent you Rs 500", "salary paid into A/c", "Debit Card XX5678 credited with refund".
- C3 ✗ **Money out read as money in**: "Rs 500 credited to beneficiary Rahul from your A/c", "Non-refundable booking: Rs 5,000 debited".
- C4 ✗ **"Charged" and "deducted" aren't known words**, so fees and charges are missed.
- C5 ✗ **Hindi and other regional-language alerts** are ignored.

## D. Alerts that aren't real payments
- D1 ✗ **Failed transactions** ("failed, will be reversed") are logged as spending.
- D2 ✗ **Advance notices** ("Rs 199 will be debited on 05-12") are logged, then the real debit is logged again.
- D3 ✗ **"UPI mandate created"** is logged as spending.
- D4 ✗ **OTP messages that mention an amount** are logged as spending.
- D5 ✗ **Promotions** ("Get Rs 500 cashback") are logged as money in without asking.
- D6 ✗ **Loan offers** ("Rs 5,00,000 credited instantly") go to Review as money in.
- D7 ✗ **Scam SMS made to look like bank alerts.**
- D8 ✗ **Credit card "payment due" reminders** are logged as a paid bill.
- D9 ✗ **Bill and insurance reminders** ("Your Airtel bill of Rs 499 is due") are logged as spending.
- D10 ✗ **Shop and app messages** (Swiggy receipts, "refund initiated, credited in 5-7 days") are logged, then the bank's alert is logged again on a different day.
- D11 ✗ **Card EMI conversions** ("Rs 30,000 at Croma converted to EMI") are logged as a second ₹30,000 spend.
- D12 ✓ Balance-only alerts, money requests, card holds and hold releases are ignored.
- D13 ? **A card hold that turns into a final charge of a different amount.**

## E. Which bank, account or card
- E1 ✓ The 12 known banks, found by name.
- E2 ✗ **Other banks become a plain "Bank SMS", with no balance**:
  - Federal, AU, RBL, IDBI, Indian Bank, BoI, Central Bank, HSBC, Standard Chartered and DBS;
  - payments banks such as Airtel, Paytm and India Post.
- E3 ✗ **Those unknown-bank alerts are switched on and off** with "Cash, UPI & manual entries" in Settings.
- E4 ✗ **Card-only companies** (Amex, OneCard, Slice, Uni, Scapia) get no account, and SBI Card is merged with SBI Bank.
- E5 ✗ **A bank's name inside the merchant name**: an ICICI alert paying "HDFC Life" is filed under HDFC.
- E6 ✗ **Two accounts at the same bank**: only one is remembered.
- E7 ✗ **Credit card, debit card and savings account at the same bank** all share one name.
- E8 ✗ **The first digits seen at a bank are remembered as yours**, even when they're a card's, or the other person's account ("transferred to A/c XX5555 from A/c XX0937").
- E9 ✗ **Long account numbers** ("A/c 50100XXXX0937") and Amex's five digits ("** 31004") aren't read.
- E10 ✗ **A RuPay credit card used through UPI.**
- E11 ✗ **Someone else's alerts on your phone** (a spouse's add-on card, a parent's account).
- E12 ✗ **Only one UPI ID is checked** when spotting transfers to yourself.

## F. Balances
- F1 ✓ "Avl bal" is saved for that bank.
- F2 ✗ **A card alert's "Available Bal"** (meaning the credit limit) is saved as the bank account's balance.
- F3 ✗ **An older alert arriving late** overwrites a newer balance.
- F4 ✗ **A second account at the same bank** overwrites the first one's balance.

## G. Merchant and person names
- G1 ✓ The name after "at" or "to", a UPI ID, or "Info:".
- G2 ✗ **The name isn't after "at" or "to"** ("spent… on AMAZON", or a bare "…IST SWIGGY"), so the payment is called "UPI payment".
- G3 ✗ **Names longer than 40 characters, or containing "\*"** ("RAZORPAY\*SOFTWARE"), are called "Payment".
- G4 ✗ **In emails, the bank's own address** (customercare@…) becomes the merchant.
- G5 ✗ **Payment-gateway names** (Razorpay, PayU, BillDesk, CCAvenue, "RZP\*", "PYU\*") show instead of the real shop.
- G6 ✗ **Cleaning removes real words**: "Air India" becomes "Air", because "India", "In", "Payments" and "Limited" are dropped.
- G7 ✗ **Known merchants are matched inside other words**:
  - "Shelly's Bakery" becomes Shell (fuel);
  - "Metro Cash and Carry" and "Metropolis Labs" become Metro (travel);
  - "Indigo Paints" becomes IndiGo.
- G8 ✗ **Glued names are missed**: "UBERINDIA" isn't recognised as Uber.
- G9 ~ **Card-network names** ("SWIGGY\*BANGALORE", "PAYTM\*UBER"): some are cleaned up.
- G10 ✗ **Names cut short in the SMS** ("BOMBAY BIRYA").
- G11 ~ **A UPI ID that's just a phone number** becomes "UPI payment".
- G12 ~ **Friends are matched by first name**, so two Rahuls collide, and one friend with several UPI IDs isn't matched.
- G13 ~ **Only about 60 merchants get a category**; the rest are "Other". Amazon Prime counts as shopping.
- G14 ~ **Cheques and loan interest** are logged as "Payment".

## H. Each kind of payment

**Credit cards**
- H1 ~ **Spends** are logged as spending, but filed under the bank.
- H2 ✗ **Bill paid from your bank account** is counted as spending.
- H3 ✗ **Bill paid through CRED or another app** is counted as spending.
- H4 ✓ The card's own "payment received" is kept out of spending.
- H5 ✗ **Spends worded "payment of", or at BillDesk**, are wrongly kept out of spending.
- H6 ✓ Refunds go to Review.
- H7 ✗ **Chargebacks** are logged as money in.
- H8 ✗ **Annual fee, GST and interest charges** are missed (C4) or logged as "Payment".
- H9 ~ **A cash withdrawal on a credit card** is logged as plain ATM cash, with no fee or interest.
- H10 ✗ **The credit limit and amount due** aren't kept.

**UPI and wallets**
- H11 ✓ Payments to shops and people.
- H12 ~ **Loading UPI Lite** counts as spending. Spends from UPI Lite send no SMS, so the load is the only record.
- H13 ✗ **Loading a Paytm or Amazon Pay wallet** is logged as money in.
- H14 ✗ **Spends from a wallet** are missed.

**Transfers and cash**
- H15 ~ **Moving money between two banks** is only seen as a transfer if both accounts are known.
- H16 ✗ **Moving money within the same bank** counts as spending (E6).
- H17 ✓ ATM withdrawals are logged as cash.
- H18 ✗ **"atm" inside a word** ("Atmosphere", "Treatment") becomes a cash withdrawal.
- H19 ~ **An ATM "cash not dispensed" reversal** goes to Review as a refund named "ATM withdrawal", and cash in hand keeps the money.
- H20 ✗ **Cash deposits** are logged as money in, and cash in hand isn't reduced.
- H21 ? **Cardless or UPI cash withdrawals.**

**Savings, investments and loans**
- H22 ✗ **SIPs** (NACH to Zerodha or Groww) count as spending.
- H23 ✗ **Opening an FD or RD** counts as spending.
- H24 ✗ **Auto-sweep in and out of an FD** is logged as money in or spending.
- H25 ~ **FD maturity, dividends and interest payouts** go to Review as "Money received".
- H26 ~ **EMIs are ticked off only if the bank writes the name you used in the plan**, which it rarely does.
- H27 ✗ **A loan paid into your account** is treated as income.

**Income**
- H28 ✓ Salary when the alert says "salary".
- H29 ~ **Salary without the word** goes to Review the first time; after that, the sender is remembered.
- H30 ~ **A salary that changes slightly** isn't matched to the plan, because the amount must be exact.
- H31 ✗ **Money from abroad** (USD inward remittance) is missed.
- H32 ~ **Tax refunds** are logged as a refund, with "Shopping" as the category.
- H33 ✗ **A returned NEFT** is logged as income.
- H34 ~ **Cashback on a credit card** counts as income instead of reducing what you spent.

**People and groups**
- H35 ✓ Money from a group friend offers "paid you back".
- H36 ✗ **You paying a friend back by UPI** isn't recognised as a settle-up; it counts as spending.
- H37 ✗ **Money you lent** (the Lent list) isn't matched when it goes out or comes back.
- H38 ~ **With trip mode on**, every payment suggests the trip group, even at home.

## I. Dates and timing
- I1 ✗ **The date in the alert is ignored**; everything is logged on today's date. So:
  - a late SMS lands on the wrong day;
  - an 11:58 pm spend on the 31st can land in the next month;
  - salary paid on the 31st counts for the wrong month;
  - an old alert you paste in lands on today.
- I2 ✗ **Alerts out of order** (a refund before its purchase).
- I3 ✗ **Travel abroad**, when the phone and the bank are in different time zones.
- I4 ? **The app left open across the change of month.**

## J. Duplicates and linking
- J1 ✓ The same alert text twice; SMS plus email; SMS plus Apple Pay or a screenshot.
- J2 ✗ **Two real payments of the same amount within a day: the second is dropped.** This happens for the same shop from the same source (two ₹30 chais), and for any shop from a different source.
- J3 ✗ **A typed-in monthly entry absorbs any payment of the same amount** that month, whatever the name or day.
- J4 ✗ **Both sides of a credit card bill payment** (bank debit and card credit) end up as two rows, or as one row of spending.
- J5 ✗ **Both sides of a transfer between your own banks** are logged separately.
- J6 ✗ **One order paid two ways** (wallet plus card) gives two alerts.
- J7 ✗ **The duplicate check stops at the month boundary**: a payment on the 31st and its alert on the 1st aren't matched.
- J8 ✓ A group expense or manual entry added first, then the bank alert for the same amount: the alert is dropped.
- J9 ✗ **The same, but the amounts differ a little** (tip, rounding): counted twice.
- J10 ~ **Bills, EMIs and subscriptions link by name plus an amount within 15%**:
  - a name the bank writes differently ("BESCOM" against "Bangalore Electricity") doesn't link;
  - a loose name can link the wrong thing: a Jio bill can be ticked off by a JioMart order of a similar amount.
- J11 ~ **A deleted alert comes back** if the same alert is pasted again.

## K. After it's logged
- K1 ~ **Payments waiting in Review aren't counted** until you confirm them, so an unchecked inbox makes the month look cheaper.
- K2 ✗ **A category you pick in Review isn't remembered** for that merchant next time.
- K3 ✗ **Rules match any text containing their word**: a rule for "ola" also catches "Coca Cola" and "Motorola".
- K4 ✗ **Rules can never match payments named "Payment" or "UPI payment"** (G2, G3).
- K5 ~ **Every Review item sends its own push**, so a busy day means many.
- K6 ~ **The Add screen's "paste to fill" uses the same reader**, so every reading problem above applies there too.

## L. Screenshots
- L1 ✓ A GPay, PhonePe or Paytm "Paid to" or "Received from" screen.
- L2 ✗ **"Payment failed" and "Pending" screens** are logged as spending.
- L3 ~ **Refund screens** count as refunds only if they say "credited" or "received"; otherwise they're logged as spending.
- L4 ✗ **If text recognition misses the ₹ sign**, the largest number wins: a fragment of the UPI reference number became ₹4,33,412.
- L5 ✗ **A history screenshot with several rows** gives the first amount, with the direction of whichever row says "Received".
- L6 ~ **A split-bill screen** gives the total, not your share.
- L7 ✗ **The bank line** ("From: HDFC Bank 0937") **and the date on the screen** are ignored.
- L8 ~ **A screen with "credited" on it is labelled CRED.** Nothing uses that label yet.
- L9 ? **Cropped or dark-mode screenshots, or app screens in Hindi.**

## M. Apple Pay
- M1 ✓ Merchant and amount.
- M2 ✗ **The card name isn't used**, so the bank or card is unknown.
- M3 ✗ **A dollar amount is logged as rupees** ("$12.99" becomes ₹13).
- M4 ? **Wallet refunds** may be logged as spending.

**What changed from the last list:**
- A1 to A3 are confirmed in the code.
- About 45 cases are new: B6, C2, C3, D9 to D11, F2 to F4, G3, G6 to G8, H19, H24, H36, H37, J7, J9, K2 to K4, L4 to L7, among others.
- One is softened: refund screenshots are now "partly" (L3).

Almost every wrong case comes from one of eight causes, so fixing those eight causes clears most of the list:
1. Alerts are handled only once your data has loaded (A).
2. Nothing filters out messages that aren't real payments (D).
3. The amount and the direction come from simple "first amount" and "first word" rules (B, C).
4. The alert's own date is ignored (I).
5. Only one account per bank is remembered, and cards aren't separate (E, F, H1 to H10).
6. The duplicate and linking checks are too loose in some places and too strict in others (J).
7. Name cleaning and the merchant list match inside other words (G).
8. Review and rules don't learn from your choices (K).

I'd start with A1, since every other fix is pointless while alerts are being lost. Next I'd build a test set from these cases, so each fix is checked on every build. Shall I start? I can also save this list in the repo as the checklist, so we can tick off items by number.