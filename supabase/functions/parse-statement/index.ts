// Reads a bank statement PDF and returns its text lines for the app to parse.
// Body: { pdf: "<base64>" }. Needs a signed-in user.
import { createClient } from "npm:@supabase/supabase-js@2";
import { pdfLines } from "./extract.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const auth = req.headers.get("Authorization") ?? "";
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!);
  const { data: { user } } = await client.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
  if (!user) return json({ error: "Please sign in again." }, 401);

  const { pdf } = await req.json().catch(() => ({}));
  if (typeof pdf !== "string" || pdf.length < 100) return json({ error: "No PDF received." }, 400);
  if (pdf.length > 14_000_000) return json({ error: "That PDF is too big (over 10 MB)." }, 413);
  try {
    const bytes = Uint8Array.from(atob(pdf), (c) => c.charCodeAt(0));
    const lines = await pdfLines(bytes);
    if (!lines.length) {
      return json({ error: "No text found in this PDF. Scanned statements can't be read; download the statement from your bank's website instead." }, 422);
    }
    return json({ lines });
  } catch (e) {
    return json({ error: `Could not read this PDF (${(e as Error).message}). If it's password protected, download an unprotected copy.` }, 422);
  }
});
