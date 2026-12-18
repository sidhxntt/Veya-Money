// The legal pages (/legal/privacy, /legal/terms, /legal/disclaimer, /legal/help), in the site's style: the splash's
// black with its glyph smoke faint at the top, the system face, white pills, the app's orange for the one accent.
// Every line is what the app does today. The app shows the same text (client/…/Views/Settings/SettingsViews.swift,
// LegalScreen and the views after it): change both together.
import { useEffect, type ReactNode } from "react";
import GlyphSmoke from "../components/GlyphSmoke";
import { BRAND } from "../site";

export type LegalKey = "privacy" | "terms" | "disclaimer" | "help";

type Doc = { tab: string; title: string; lead: string; sections: [string, ReactNode][] };

const UPDATED = "17 December 2026";

const DOCS: Record<LegalKey, Doc> = {
  privacy: {
    tab: "Privacy Policy",
    title: "Privacy Policy",
    lead: "What Veya Money collects, where it lives, and what you control.",
    sections: [
      ["What we collect", "Your name, whether you sign in with Apple or Google (and the email address they share, if any), your UPI ID if you add it, the payments you log, your plans and goals, and the groups you share."],
      ["Your bank messages", "Your SMS never leave your iPhone, unless you choose to send us one (below). Auto-logging reads only the alerts you point at it: a bank SMS your Shortcuts automation hands over, or an alert or photo you add yourself. They are read on your iPhone, and the message text stays there. What is saved to your account is the payment it describes: the amount, the other side's name or UPI ID, the last digits of your account or card, the bank's reference number, the category and the day, with a fingerprint of the message so the same alert isn't logged twice. How the app reads them can be updated from our server; that only changes the words it looks for and sends nothing about your messages."],
      ["Sending us an SMS", "If a bank SMS was read wrong or not at all, you can send us that one message, from the payment or from Add. Before it goes, the app shows you exactly what will be sent: the text with every digit replaced with X, so amounts, account numbers, dates, references and phone numbers don't go; names and words go as shown. With it go the bank, what you said was wrong, and the app's version. It is only ever the one message you tapped, never sent automatically. It isn't kept with your account, and we delete it after 90 days."],
      ["No bank login", "Veya Money never asks for your net banking password, card details or UPI PIN, and it never moves money. Settling up opens your own UPI app."],
      ["Where it's kept", "What you log is saved to your account on Veya Money's servers, so it is there when you sign in on another iPhone. Receipt photos you add are kept with it."],
      ["Wren", "Questions your iPhone can answer, it answers on its own. For the rest, it sends the question with a short summary it puts together: this month's spending by category, your budgets, plan and goals, bills and EMIs due, and group balances. If you tap Ask Wren on a card, it also sends that card's figures, such as the shops and amounts behind it, or who owes whom in that group. Never your messages or statements. Those answers are written by Claude, an AI model made by Anthropic, through our server."],
      ["The weekly magazine", "The Money Edit is the same for everyone and is written with AI from public sources, each one named. Which stories are for you is worked out on your iPhone and never sent to us."],
      ["Who can see it", "People in a group see the expenses in that group and your share of them. Nobody sees your personal payments."],
      ["Crash reports", "When the app crashes or a sync fails, Veya Money sends a report to Sentry, the service we use to find and fix bugs. It says what went wrong and where, with the app and iOS version, your iPhone model and your account's id number. Never your payments, amounts, names, messages or contacts."],
      ["Is auto-logging working", "So we notice when an iOS update stops auto-logging, the app sends our server your iPhone's iOS version with its requests, and counts how often it's opened. Each time Shortcuts hands it a bank SMS it can read, it also says how many have come since it last said. When it gets one from a bank it can't read, it counts it with the bank's name and the reason (for example, no amount found), so we notice when a bank changes how it words its SMS. Never the message itself, an amount or a name. We keep only running totals for each iOS version and each bank, not linked to your account."],
      ["Never sold", "We never sell your data, and we never share it with advertisers."],
      ["Your choices", "Turn any auto-logging source off, lock the app with Face ID, hide amounts, download any month as a CSV statement, or delete your account. Deleting it removes your personal data, sessions, devices and receipt photos. In groups your name, phone and UPI ID are wiped; the amounts stay, so everyone else's balances still add up."],
    ],
  },
  terms: {
    tab: "Terms of Service",
    title: "Terms of Service",
    lead: "The rules for using Veya Money, in plain words.",
    sections: [
      ["Using Veya Money", "Veya Money helps you track spending, plan your money and split costs with people you choose. You are responsible for the accuracy of what you record, and for keeping your iPhone and your account secure."],
      ["Not a bank", "Veya Money is not a bank or a payment app. It never holds or moves your money. Settling up hands you over to your own UPI app, and Veya Money only records that the settlement happened."],
      ["Groups", "You are responsible for settling balances with the people you share groups with. Balances are worked out from what the group's members record."],
      ["Your content", "What you log belongs to you. You let Veya Money store and process it to provide the app's features, including sync between your devices, groups and Wren."],
      ["It reads, it can misread", "Alerts are read automatically and can be read wrong; anything Veya Money isn't sure about waits in To review for you. Wren's answers can be wrong too. Check before you rely on them."],
      ["Fair use", "Don't misuse the app, try to break it, or add anyone else's details without their permission."],
      ["Availability", "Veya Money is an iPhone app, for iOS 18 and later. Some features depend on iOS, on Shortcuts and on the alerts your bank sends."],
      ["Ending the agreement", "You can stop using Veya Money and delete your account at any time. We may suspend accounts that break these terms or use the app to harm other people."],
    ],
  },
  disclaimer: {
    tab: "Disclaimer",
    title: "Not financial advice",
    lead: "What Veya Money's plans, numbers and Wren are, and what they aren't.",
    sections: [
      ["General information", "Money plans, budgets, insights, Grow, The Money Edit and Wren's answers are general information to help you see your own money. They are not financial, investment, tax or legal advice."],
      ["Grow", "Grow shows the basics to sort out first, what you keep each month, and when each goal's money is needed: under 3 years (keep it safe), 3 to 7 years (part safe, part growth) or 7 years or more (room to grow). It names a kind of risk for each goal, never a fund, stock or product, and never how to split money between kinds of investment. It isn't investment advice. Returns aren't guaranteed, and money in equity can fall in the short term. Check with a SEBI-registered adviser before big decisions."],
      ["Your numbers", "Figures come from the alerts you send and what you enter, and can be incomplete or misread. Check them against your bank before you act on them."],
      ["Your decisions", "What you do with your money is your decision. Veya Money is not a bank, an adviser or a party to any payment."],
    ],
  },
  help: {
    tab: "Help",
    title: "Help",
    lead: "Getting set up, fixing a payment, and your data.",
    sections: [
      ["Bank SMS", "In the app, tap Live at the top of Home (or open Auto-logging in Settings) and follow the Shortcuts steps. A Shortcuts automation hands each bank SMS to Veya Money as it arrives, and the payment logs itself."],
      ["Which payments come through", "Every payment your bank sends an SMS for, whichever app or card you used. Cash and anything else: add it with the keypad, scan the bill, or pick a photo of it."],
      ["A payment looks wrong", "Open it to change the name, the amount or the category. Anything Veya Money wasn't sure about waits in To review, and Rules can sort payments like it for you next time."],
      ["Log faster", "Say “Log an expense in Veya Money” to Siri, or add a widget to your home or lock screen to log in one tap."],
      ["Privacy settings", "In Settings, Privacy: lock the app with Face ID, hide amounts (they show as ₹ ••••), or clear Wren's chat."],
      ["Your data", "Download any month as a CSV statement from its page in Past months. Delete your account from Profile; it can't be undone."],
    ],
  },
};

const ORDER: LegalKey[] = ["privacy", "terms", "disclaimer", "help"];

const Chevron = () => (
  <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M10 3.5 5.5 8l4.5 4.5" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" /></svg>
);

export default function Legal({ page }: { page: LegalKey }) {
  const doc = DOCS[page];
  useEffect(() => { document.title = `${doc.title} · ${BRAND}`; window.scrollTo(0, 0); }, [doc.title]);
  const sections = doc.sections;
  return (
    <div className="lgl">
      <style>{css}</style>
      <div className="lgl-smoke" aria-hidden="true"><GlyphSmoke /></div>
      <div className="lgl-in">
        <header className="lgl-top">
          <a className="lgl-brand" href="/">{BRAND}</a>
          <a className="lgl-back" href="/"><Chevron />Back to the site</a>
        </header>
        <nav className="lgl-tabs" aria-label="Legal">
          {ORDER.map((k) => (
            <a key={k} href={`/legal/${k}`} aria-current={k === page ? "page" : undefined}>{DOCS[k].tab}</a>
          ))}
        </nav>
        <main>
          <p className="lgl-kick">Updated {UPDATED}</p>
          <h1>{doc.title}</h1>
          <p className="lgl-lead">{doc.lead}</p>
          <ol className="lgl-list">
            {sections.map(([h, body], i) => (
              <li key={h}>
                <span className="lgl-n" aria-hidden="true">{i + 1}</span>
                <div>
                  <h2>{h}</h2>
                  <p>{body}</p>
                </div>
              </li>
            ))}
          </ol>
        </main>
        <footer className="lgl-foot">
          <span>{BRAND} never moves your money, and it is not a bank.</span>
          <span>© 2026 {BRAND}</span>
        </footer>
      </div>
    </div>
  );
}

const SF = `-apple-system,BlinkMacSystemFont,"SF Pro Text","Inter Tight",system-ui,sans-serif`;
const SFD = `-apple-system,BlinkMacSystemFont,"SF Pro Display","Inter Tight",system-ui,sans-serif`;
const css = `
.lgl{position:relative;min-height:100svh;background:#0A0A0C;color:#fff;font-family:${SF};-webkit-font-smoothing:antialiased;line-height:1.4;overflow:hidden}
.lgl *{box-sizing:border-box}
.lgl a{color:inherit;text-decoration:none}
.lgl-smoke{position:absolute;inset:0 0 auto;height:520px;opacity:.3;pointer-events:none;-webkit-mask-image:linear-gradient(#000,transparent);mask-image:linear-gradient(#000,transparent)}
.lgl-in{position:relative;max-width:1060px;margin:0 auto;padding:36px 48px 56px}
.lgl-top{display:flex;align-items:center;justify-content:space-between;gap:16px}
.lgl-brand{font-family:${SFD};font-size:24px;font-weight:700;letter-spacing:-.02em}
.lgl-back{display:inline-flex;align-items:center;gap:8px;height:48px;padding:0 20px 0 16px;border-radius:24px;border:1px solid rgba(255,255,255,.22);font-size:16px;font-weight:500;color:rgba(255,255,255,.86);transition:background .2s,color .2s,border-color .2s}
.lgl-back svg{width:16px;height:16px}
.lgl-back:hover{background:#fff;color:#0b0b0c;border-color:#fff}
.lgl-tabs{display:flex;flex-wrap:wrap;gap:10px;margin-top:52px}
.lgl-tabs a{height:46px;padding:0 18px;border-radius:23px;display:inline-flex;align-items:center;border:1px solid rgba(255,255,255,.2);font-size:16px;font-weight:500;color:rgba(255,255,255,.78);transition:background .2s,color .2s,border-color .2s}
.lgl-tabs a:hover{color:#fff;border-color:rgba(255,255,255,.5)}
.lgl-tabs a[aria-current]{background:#fff;color:#0b0b0c;border-color:#fff;font-weight:600}
.lgl a:focus-visible{outline:2px solid #fff;outline-offset:3px}
.lgl main{margin-top:68px}
.lgl-kick{margin:0;font-size:14px;font-weight:600;letter-spacing:.06em;text-transform:uppercase;color:#FF5A1F}
.lgl h1{margin:14px 0 0;font-family:${SFD};font-size:clamp(46px,8vw,96px);font-weight:700;line-height:1;letter-spacing:-.045em}
.lgl-lead{margin:26px 0 0;font-size:clamp(18px,2vw,22px);font-weight:500;color:rgba(255,255,255,.62)}
.lgl-list{list-style:none;margin:58px 0 0;padding:0;border-top:1px solid rgba(255,255,255,.12)}
.lgl-list li{display:grid;grid-template-columns:40px 1fr;gap:28px;padding:38px 0 40px;border-bottom:1px solid rgba(255,255,255,.12)}
.lgl-n{width:40px;height:40px;border-radius:50%;background:#fff;color:#0b0b0c;display:grid;place-items:center;font-size:16px;font-weight:600;font-variant-numeric:tabular-nums;margin-top:-4px}
.lgl h2{margin:0;font-family:${SFD};font-size:26px;font-weight:600;letter-spacing:-.02em;line-height:1.2}
.lgl-list p{margin:12px 0 0;max-width:62ch;font-size:19px;line-height:1.6;color:rgba(255,255,255,.66)}
.lgl-list p a{color:#fff;text-decoration:underline;text-underline-offset:3px}
.lgl-foot{display:flex;flex-wrap:wrap;justify-content:space-between;gap:10px;margin-top:56px;font-size:14px;color:rgba(255,255,255,.44)}
@media (max-width:700px){
  .lgl-in{padding:22px 22px 40px}
  .lgl-brand{font-size:21px}
  .lgl-back{height:42px;padding:0 16px 0 12px;font-size:15px}
  .lgl-tabs{margin-top:34px;gap:8px}
  .lgl-tabs a{height:40px;padding:0 14px;font-size:14.5px}
  .lgl main{margin-top:44px}
  .lgl-list{margin-top:40px}
  .lgl-list li{grid-template-columns:32px 1fr;gap:16px;padding:28px 0 30px}
  .lgl-n{width:32px;height:32px;font-size:14px;margin-top:-2px}
  .lgl h2{font-size:21px}
  .lgl-list p{font-size:16.5px}
}
`;
