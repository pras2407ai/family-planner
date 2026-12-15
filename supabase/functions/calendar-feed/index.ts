// A private calendar feed (iCalendar) the iPhone Calendar app can subscribe to:
// family planner items plus family members' shared calendar events.
import { createClient } from "npm:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

const esc = (s: string) =>
  s.replace(/\\/g, "\\\\").replace(/;/g, "\;").replace(/,/g, "\\,").replace(/\r?\n/g, "\\n");
const utc = (d: Date) => d.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
const day = (d: Date) => d.toISOString().slice(0, 10).replace(/-/g, "");
const fold = (line: string) => {
  const out: string[] = [];
  let s = line;
  while (s.length > 73) {
    out.push(s.slice(0, 73));
    s = " " + s.slice(73);
  }
  out.push(s);
  return out.join("\r\n");
};

Deno.serve(async (req) => {
  const key = new URL(req.url).searchParams.get("key") ?? "";
  const { data: link } = await db.from("user_links").select("user_id").eq("feed_token", key).maybeSingle();
  if (!link) return new Response("Unknown calendar link", { status: 404 });
  const me = link.user_id as string;

  const { data: fm } = await db.from("family_members").select("family_id").eq("user_id", me).maybeSingle();
  let peers: string[] = [me];
  if (fm) {
    const { data } = await db.from("family_members").select("user_id").eq("family_id", fm.family_id);
    peers = (data ?? []).map((r) => r.user_id as string);
  }
  const { data: profs } = await db.from("profiles").select("id, display_name").in("id", peers);
  const name = (id: string) =>
    id === me ? "" : (profs?.find((p) => p.id === id)?.display_name || "Family");

  const since = new Date(Date.now() - 60 * 86400000).toISOString();
  const { data: owned } = await db.from("items").select("*, item_invitees(*)").in("owner_id", peers)
    .neq("status", "closed");
  const { data: inv } = await db.from("item_invitees").select("item_id, response").eq("user_id", me);
  const invMap = new Map((inv ?? []).map((r) => [r.item_id as string, r.response as string]));
  let items = owned ?? [];
  const missing = [...invMap.keys()].filter((id) => !items.some((i) => i.id === id));
  if (missing.length) {
    const { data } = await db.from("items").select("*, item_invitees(*)").in("id", missing).neq("status", "closed");
    items = items.concat(data ?? []);
  }
  items = items.filter((i) =>
    (i.owner_id === me || (invMap.has(i.id) && invMap.get(i.id) !== "declined") || !i.is_private) &&
    (i.starts_at ?? i.due_at)
  );

  const { data: events } = await db.from("calendar_events").select("*").in("user_id", peers)
    .neq("user_id", me).gte("ends_at", since);

  const lines = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Family Planner//EN", "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH", "X-WR-CALNAME:Family Planner", "REFRESH-INTERVAL;VALUE=DURATION:PT30M",
    "X-PUBLISHED-TTL:PT30M",
  ];
  const now = utc(new Date());
  for (const i of items) {
    const start = new Date(i.starts_at ?? i.due_at);
    const end = i.ends_at ? new Date(i.ends_at) : new Date(start.getTime() + (i.kind === "appointment" ? 3600000 : 900000));
    const deadline = i.kind === "appointment" ? end : start;
    const pastDue = i.status === "open" && deadline.getTime() < Date.now();
    const who = name(i.owner_id);
    const mark = i.status === "completed" ? "✓ " : pastDue ? "⚠ Past due: " : i.kind === "todo" ? "☐ " : i.kind === "reminder" ? "⏰ " : "";
    const reply = invMap.get(i.id);
    lines.push("BEGIN:VEVENT", `UID:item-${i.id}@familyplanner`, `DTSTAMP:${now}`);
    if (i.all_day) {
      lines.push(`DTSTART;VALUE=DATE:${day(start)}`, `DTEND;VALUE=DATE:${day(new Date(start.getTime() + 86400000))}`);
    } else {
      lines.push(`DTSTART:${utc(start)}`, `DTEND:${utc(end)}`);
    }
    lines.push(fold(`SUMMARY:${esc(mark + i.title + (who ? ` (${who})` : ""))}`));
    const notes = [i.notes, reply === "pending" ? "Waiting for your reply in Family Planner" : null]
      .filter(Boolean).join("\n");
    if (notes) lines.push(fold(`DESCRIPTION:${esc(notes)}`));
    if (i.location) lines.push(fold(`LOCATION:${esc(i.location)}`));
    if (i.kind === "appointment" && i.status === "open" && !pastDue) {
      lines.push("BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:Reminder", "TRIGGER:-PT30M", "END:VALARM");
    }
    lines.push("END:VEVENT");
  }
  for (const e of events ?? []) {
    const s = new Date(e.starts_at), en = new Date(e.ends_at);
    lines.push("BEGIN:VEVENT", `UID:cal-${e.id}@familyplanner`, `DTSTAMP:${now}`);
    if (e.all_day) {
      lines.push(`DTSTART;VALUE=DATE:${day(s)}`, `DTEND;VALUE=DATE:${day(en)}`);
    } else {
      lines.push(`DTSTART:${utc(s)}`, `DTEND:${utc(en)}`);
    }
    lines.push(fold(`SUMMARY:${esc(`${name(e.user_id)}: ${e.title || "Busy"}`)}`));
    if (e.location) lines.push(fold(`LOCATION:${esc(e.location)}`));
    lines.push("TRANSP:TRANSPARENT", "END:VEVENT");
  }
  lines.push("END:VCALENDAR");
  return new Response(lines.join("\r\n") + "\r\n", {
    headers: { "Content-Type": "text/calendar; charset=utf-8", "Cache-Control": "no-store" },
  });
});
