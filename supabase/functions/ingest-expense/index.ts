// Receives a bank text forwarded by the iPhone Shortcuts automation and saves
// it as an expense if it's a payment. Auth: the person's private ingest key.
import { createClient } from "npm:@supabase/supabase-js@2";
import { parse } from "./parser.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const url = new URL(req.url);
  let token = url.searchParams.get("key") ?? "";
  let text = "";
  let sender = "";
  if (req.method === "POST") {
    const raw = await req.text();
    try {
      const b = JSON.parse(raw);
      token = b.key ?? token;
      text = String(b.text ?? "");
      sender = String(b.sender ?? "");
    } catch {
      text = raw;
    }
  } else {
    text = url.searchParams.get("text") ?? "";
  }
  if (!token) return json({ error: "missing key" }, 401);
  const { data: link } = await db.from("user_links").select("user_id").eq("ingest_token", token).maybeSingle();
  if (!link) return json({ error: "unknown key" }, 401);

  const p = await parse(text, new Date(), sender);
  if (!p) return json({ saved: false, reason: "not a payment message" });
  const { error } = await db.from("expenses").upsert({
    user_id: link.user_id,
    amount: p.amount,
    currency: p.currency,
    merchant: p.merchant,
    category: p.category,
    occurred_at: new Date().toISOString(),
    source: "sms",
    source_hash: p.hash,
    raw_text: p.rawText,
  }, { onConflict: "user_id,source_hash", ignoreDuplicates: true });
  if (error) return json({ error: error.message }, 500);
  return json({ saved: true, amount: p.amount, currency: p.currency, merchant: p.merchant, category: p.category });
});
