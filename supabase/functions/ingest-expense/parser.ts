// TypeScript port of lib/services/expense_parser.dart (keep the two in step).

export interface ParsedExpense {
  amount: number;
  currency: string;
  merchant: string;
  category: string;
  hash: string;
  rawText: string;
}

const ignore = new RegExp(
  "\\b(otp|one[- ]time password|verification code|verificatiecode|will be debited|" +
    "due on|is due|payment due|min(imum)? amount due|declined|failed|unsuccessful|" +
    "reversed|refund(ed)?|cashback|credited to your|has been credited|received from|" +
    "request(ed)? money|collect request|e-?mandate|autopay (set ?up|registered)|" +
    "statement (is )?(generated|ready)|ontvangen van|bijgeschreven)\\b",
  "i",
);
const debit = new RegExp(
  "\\b(debited|debit|spent|paid|payment of|purchase|purchased|withdrawn|withdrawal|" +
    "sent|charged|txn|transaction|transferred to|used (at|for)|" +
    "betaald|betaling|afgeschreven|afschrijving|uitgave|pinbetaling|ideal)\\b",
  "i",
);
const cur = "(rs\\.?|inr|₹|eur|€|usd|us\\$|\\$|gbp|£|aed|sgd|chf)";
const num = "(\\d(?:[\\d,.]*\\d)?)";
const amountBefore = new RegExp(`${cur}\\s?${num}`, "i");
const amountAfter = new RegExp(`${num}\\s?${cur}(?![a-z])`, "i");

const merchantPatterns = [
  /\b(?:at|@)\s+([A-Za-z0-9][\w&\-.\s*/]{1,40})/gi,
  /\bto\s+(?:vpa\s+)?([A-Za-z0-9][\w&@\-.\s*/]{1,40})/gi,
  /\btowards\s+([A-Za-z0-9][\w&\-.\s*/]{1,40})/gi,
  /\b(?:info|merchant)[:\s]+([A-Za-z0-9][\w&\-.\s*/]{1,40})/gi,
  /\b(?:bij|aan)\s+([A-Za-z0-9][\w&\-.\s*/]{1,40})/gi,
];
const merchantStop = new RegExp(
  "\\s+(on|ref|refno|reference|using|via|from|avl|available|bal|balance|upi|imps|neft|" +
    "with|for|dated|date|txn|card|a/c|acct|account|is|was|not|if|op|met|van|call|sms)\\b.*$|" +
    "[.,;:]\\s.*$|\\s{2,}.*$",
  "i",
);

export const categoryKeywords: Record<string, string[]> = {
  "Groceries": ["albert heijn", "ah to go", "jumbo", "lidl", "aldi", "plus ", "dirk", "coop", "spar", "picnic", "crisp", "ekoplaza", "tesco", "sainsbury", "walmart", "costco", "bigbasket", "blinkit", "zepto", "dmart", "reliance fresh", "more supermarket", "grofers", "instamart", "supermarket", "grocery", "groceries", "kirana", "carrefour"],
  "Dining": ["restaurant", "cafe", "café", "coffee", "starbucks", "mcdonald", "burger", "kfc", "domino", "pizza", "subway", "swiggy", "zomato", "thuisbezorgd", "uber eats", "deliveroo", "just eat", "bakery", "bar ", "eatery", "dhaba", "food"],
  "Transport": ["uber", "ola", "lyft", "bolt", "rapido", "ns ", "ns.nl", "ov-chipkaart", "gvb", "ret ", "htm", "metro", "railway", "irctc", "shell", "bp ", "esso", "texaco", "tinq", "tango", "indian oil", "hpcl", "bharat petroleum", "fuel", "petrol", "parking", "q-park", "fastag", "toll", "taxi"],
  "Shopping": ["amazon", "bol.com", "flipkart", "myntra", "ajio", "zalando", "h&m", "zara", "primark", "hema", "action", "ikea", "decathlon", "mediamarkt", "coolblue", "croma", "nykaa", "kruidvat", "etos", "shop", "store", "mall"],
  "Bills & Utilities": ["electricity", "energy", "vattenfall", "eneco", "essent", "water", "gas ", "broadband", "internet", "ziggo", "kpn", "odido", "t-mobile", "vodafone", "airtel", "jio", "vi ", "bsnl", "recharge", "postpaid", "insurance", "verzekering", "lic ", "rent", "huur", "gemeente", "belasting", "tax", "bescom", "tata power", "adani"],
  "Subscriptions": ["netflix", "spotify", "prime video", "amazon prime", "disney", "hotstar", "youtube", "apple.com", "icloud", "google play", "google one", "videoland", "hbo", "chatgpt", "openai", "claude", "anthropic", "microsoft", "adobe", "subscription", "membership"],
  "Health": ["pharmacy", "apotheek", "chemist", "medical", "hospital", "clinic", "doctor", "huisarts", "tandarts", "dentist", "apollo", "medplus", "pharmeasy", "1mg", "gym", "basic-fit", "fitness", "cult.fit"],
  "Kids & Education": ["school", "tuition", "class", "academy", "kinderopvang", "daycare", "creche", "toys", "intertoys", "books", "course", "udemy", "byju", "swimming", "zwemles"],
  "Travel": ["airline", "airways", "klm", "transavia", "ryanair", "easyjet", "indigo", "air india", "vistara", "booking.com", "airbnb", "hotel", "makemytrip", "goibibo", "expedia", "agoda", "oyo"],
  "Entertainment": ["pathe", "pathé", "cinema", "bookmyshow", "pvr", "inox", "concert", "ticketmaster", "steam", "playstation", "xbox", "nintendo"],
  "Cash": ["atm", "cash withdrawal", "geldautomaat", "withdrawn"],
  "Transfers": ["transferred to", "sent to", "tikkie", "paypal", "wise", "revolut"],
};

export function categorize(text: string): string {
  const t = ` ${text.toLowerCase()} `;
  for (const [cat, keys] of Object.entries(categoryKeywords)) {
    if (keys.some((k) => t.includes(k))) return cat;
  }
  return "Other";
}

function normCurrency(token: string): string {
  const t = token.toLowerCase().replaceAll(".", "");
  if (t === "rs" || t === "inr" || t === "₹") return "INR";
  if (t === "eur" || t === "€") return "EUR";
  if (t === "usd" || t === "$" || t === "us$") return "USD";
  if (t === "gbp" || t === "£") return "GBP";
  return t.toUpperCase();
}

export function parseAmount(raw: string): number | null {
  let s = raw.replace(/\s/g, "");
  const lastDot = s.lastIndexOf("."), lastComma = s.lastIndexOf(",");
  if (lastDot >= 0 && lastComma >= 0) {
    s = lastComma > lastDot ? s.replaceAll(".", "").replace(",", ".") : s.replaceAll(",", "");
  } else if (lastComma >= 0) {
    const decimals = s.length - lastComma - 1;
    s = decimals === 3 && s.indexOf(",") === lastComma && s.length > 4
      ? s.replaceAll(",", "")
      : decimals <= 2 ? s.replaceAll(",", ".") : s.replaceAll(",", "");
  } else if (lastDot >= 0) {
    const decimals = s.length - lastDot - 1;
    if (decimals === 3 && s.length > 4) s = s.replaceAll(".", "");
  }
  const v = Number(s);
  return Number.isFinite(v) ? v : null;
}

export function extractMerchant(text: string): string | null {
  for (const p of merchantPatterns) {
    p.lastIndex = 0;
    for (const m of text.matchAll(p)) {
      let name = m[1].replace(merchantStop, "").trim().replace(/\s+/g, " ");
      if (name.length < 2) continue;
      if (/^(?:(?:your|you|the|a|an|card|account|a\/c|acct|ac|xx\w*)\b|\d)/i.test(name)) continue;
      if (/^\d+[-/]/.test(name)) continue;
      return name.slice(0, 40);
    }
  }
  return null;
}

async function sha1(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-1", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export async function parse(text: string, receivedAt: Date, sender = ""): Promise<ParsedExpense | null> {
  const body = text.replace(/\n/g, " ").trim();
  if (!body || ignore.test(body) || !debit.test(body)) return null;
  const mb = body.match(amountBefore);
  const m = mb ?? body.match(amountAfter);
  if (!m) return null;
  const currency = normCurrency(mb ? m[1] : m[2]);
  const amount = parseAmount(mb ? m[2] : m[1]);
  if (amount == null || amount <= 0 || amount > 10000000) return null;
  const parts = sender.split(/[-.]/);
  const merchant = extractMerchant(body) ?? (sender ? parts[parts.length - 1] || sender : "Unknown");
  return {
    amount,
    currency,
    merchant,
    category: categorize(`${merchant} ${body}`),
    hash: await sha1(`${Math.floor(receivedAt.getTime() / 60000)}|${body}`),
    rawText: body.slice(0, 500),
  };
}
