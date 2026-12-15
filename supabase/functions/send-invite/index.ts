// Saves a family invite and emails it from the family's Gmail account.
// Secrets: GMAIL_USER, GMAIL_APP_PASSWORD (a Google app password).
import { createClient } from "npm:@supabase/supabase-js@2";
import { SMTPClient } from "https://deno.land/x/denomailer@1.6.0/mod.ts";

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

  const gmailUser = Deno.env.get("GMAIL_USER");
  const gmailPass = Deno.env.get("GMAIL_APP_PASSWORD");
  if (!gmailUser || !gmailPass) return json({ error: "Email sending isn't set up yet." }, 500);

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

  const client = new SMTPClient({
    connection: { hostname: "smtp.gmail.com", port: 465, tls: true, auth: { username: gmailUser, password: gmailPass } },
  });
  try {
    await client.send({
      from: `Family Planner <${gmailUser}>`,
      replyTo: user.email ?? gmailUser,
      to,
      subject: `${from} invited you to Family Planner`,
      content: text,
      html,
    });
  } catch (e) {
    return json({ error: `Invite saved, but the email failed: ${e instanceof Error ? e.message : e}` }, 502);
  } finally {
    await client.close().catch(() => {});
  }
  return json({ sent: true });
});
