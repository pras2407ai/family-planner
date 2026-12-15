// Saves a family invite and emails it through Brevo.
// Secrets: BREVO_API_KEY, BREVO_SENDER_EMAIL (a sender verified in Brevo).
import { createClient } from "npm:@supabase/supabase-js@2";

const WEB_APP = "https://pras2407ai.github.io/family-planner/";
const ANDROID = "https://github.com/pras2407ai/family-planner/releases/latest";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });
const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const authHeader = req.headers.get("Authorization") ?? "";
  // Acts as the signed-in person, so row level security still applies.
  const asUser = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user } } = await asUser.auth.getUser(authHeader.replace(/^Bearer\s+/i, ""));
  if (!user) return json({ error: "Please sign in again." }, 401);

  const { email } = await req.json().catch(() => ({}));
  const to = String(email ?? "").trim().toLowerCase();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(to)) return json({ error: "That email address doesn't look right." }, 400);

  const { data: fm } = await asUser.from("family_members").select("family_id").eq("user_id", user.id).maybeSingle();
  if (!fm) return json({ error: "Create or join a family first." }, 400);
  const { data: fam } = await asUser.from("families").select("name, invite_code").eq("id", fm.family_id).single();
  const { data: me } = await asUser.from("profiles").select("display_name").eq("id", user.id).single();
  const from = me?.display_name || user.email || "Your family";

  const { error: insErr } = await asUser.from("family_invites").insert({
    family_id: fm.family_id, email: to, invited_by: user.id,
  });
  if (insErr) return json({ error: insErr.message }, 400);

  const apiKey = Deno.env.get("BREVO_API_KEY");
  const sender = Deno.env.get("BREVO_SENDER_EMAIL");
  if (!apiKey || !sender) return json({ error: "Invite saved, but email sending isn't set up yet." }, 500);

  const text =
    `${from} invited you to join the family "${fam!.name}" in Family Planner, to share calendars, ` +
    `to-dos, the grocery list and expenses.\n\n` +
    `iPhone: open ${WEB_APP} in Safari, then Share > Add to Home Screen.\n` +
    `Android: download the app from ${ANDROID} (tap the .apk file).\n\n` +
    `Sign up with this email address (${to}) and accept the invite on the Family tab, ` +
    `or tap Join with code and enter ${fam!.invite_code}.`;
  const html = `<div style="font-family:system-ui,sans-serif;max-width:520px;line-height:1.5">
<h2 style="margin:0 0 8px">Join "${esc(fam!.name)}" on Family Planner</h2>
<p>${esc(from)} invited you to share calendars, to-dos, the grocery list and expenses.</p>
<p><a href="${WEB_APP}" style="background:#3F6CDF;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">Open on iPhone</a>
&nbsp; <a href="${ANDROID}">Download for Android</a></p>
<p>On iPhone, open the link in Safari and tap Share &rarr; Add to Home Screen.</p>
<p>Sign up with <b>${esc(to)}</b> and accept the invite on the Family tab, or use join code
<b style="font-size:18px;letter-spacing:2px">${esc(fam!.invite_code)}</b>.</p></div>`;

  const res = await fetch("https://api.brevo.com/v3/smtp/email", {
    method: "POST",
    headers: { "api-key": apiKey, "Content-Type": "application/json", "Accept": "application/json" },
    body: JSON.stringify({
      sender: { name: "Family Planner", email: sender },
      replyTo: { email: user.email ?? sender },
      to: [{ email: to }],
      subject: `${from} invited you to Family Planner`,
      htmlContent: html,
      textContent: text,
    }),
  });
  if (res.status === 401 || res.status === 403) {
    return json({ error: "Invite saved, but the Brevo key was refused (expired, or IP blocking is on). " +
      "Make a new key in Brevo and update BREVO_API_KEY in Supabase." }, 502);
  }
  if (!res.ok) {
    const detail = await res.text();
    return json({ error: `Invite saved, but the email failed: ${detail.slice(0, 200)}` }, 502);
  }
  return json({ sent: true });
});
