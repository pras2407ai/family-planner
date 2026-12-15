// Copies calendars people shared by link (iCloud public calendar, Google
// secret iCal address, Outlook ICS) into calendar_events so the family sees them.
// Called by the app for the signed-in person, and every 30 minutes by pg_cron.
import { createClient } from "npm:@supabase/supabase-js@2";
import ICAL from "npm:ical.js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { "Content-Type": "application/json" } });

type Sub = { id: string; user_id: string; name: string; url: string };

async function syncOne(sub: Sub): Promise<number> {
  const url = sub.url.trim().replace(/^webcals?:\/\//i, "https://");
  const res = await fetch(url, { headers: { "User-Agent": "FamilyPlanner/1.0" } });
  if (!res.ok) throw new Error(`Calendar link returned ${res.status}`);
  const text = await res.text();
  if (!text.includes("BEGIN:VCALENDAR")) throw new Error("That link is not a calendar (.ics) link");

  const comp = new ICAL.Component(ICAL.parse(text));
  for (const tz of comp.getAllSubcomponents("vtimezone")) ICAL.TimezoneService.register(tz);
  const from = new Date(Date.now() - 14 * 86400000);
  const to = new Date(Date.now() + 90 * 86400000);
  const vevents = comp.getAllSubcomponents("vevent");
  const events = new Map<string, ICAL.Event>();
  const exceptions: ICAL.Event[] = [];
  for (const v of vevents) {
    const e = new ICAL.Event(v);
    if (e.isRecurrenceException()) exceptions.push(e);
    else events.set(e.uid, e);
  }
  for (const ex of exceptions) events.get(ex.uid)?.relateException(ex);

  const rows: Record<string, unknown>[] = [];
  const add = (uid: string, title: string, loc: string | null, s: ICAL.Time, e: ICAL.Time) => {
    const sd = s.toJSDate(), ed = (e ?? s).toJSDate();
    if (ed < from || sd > to) return;
    const allDay = s.isDate;
    const toIso = (t: ICAL.Time, d: Date) =>
      allDay ? new Date(Date.UTC(t.year, t.month - 1, t.day)).toISOString() : d.toISOString();
    rows.push({
      user_id: sub.user_id,
      source_id: `sub:${sub.id}:${uid}:${sd.getTime()}`,
      calendar_name: sub.name,
      title: title || "Busy",
      location: loc,
      starts_at: toIso(s, sd),
      ends_at: toIso(e ?? s, ed),
      all_day: allDay,
      synced_at: new Date().toISOString(),
    });
  };
  for (const e of events.values()) {
    if (e.component.getFirstPropertyValue("status")?.toString().toUpperCase() === "CANCELLED") continue;
    if (!e.isRecurring()) {
      add(e.uid, e.summary, e.location, e.startDate, e.endDate);
      continue;
    }
    const it = e.iterator();
    let n = 0;
    for (let t = it.next(); t && n < 500; t = it.next(), n++) {
      if (t.toJSDate() > to) break;
      const d = e.getOccurrenceDetails(t);
      add(e.uid, d.item.summary, d.item.location, d.startDate, d.endDate);
    }
  }
  await db.from("calendar_events").delete().eq("user_id", sub.user_id).like("source_id", `sub:${sub.id}:%`);
  for (let i = 0; i < rows.length; i += 500) {
    const { error } = await db.from("calendar_events").upsert(rows.slice(i, i + 500), {
      onConflict: "user_id,source_id",
    });
    if (error) throw new Error(error.message);
  }
  return rows.length;
}

Deno.serve(async (req) => {
  const auth = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  let subs: Sub[] = [];
  const { data: u } = auth ? await db.auth.getUser(auth) : { data: { user: null } };
  if (u?.user) {
    const { data } = await db.from("calendar_subscriptions").select("id,user_id,name,url").eq("user_id", u.user.id);
    subs = data ?? [];
  } else {
    const cutoff = new Date(Date.now() - 25 * 60000).toISOString();
    const { data } = await db.from("calendar_subscriptions").select("id,user_id,name,url")
      .or(`last_synced_at.is.null,last_synced_at.lt.${cutoff}`).limit(50);
    subs = data ?? [];
  }
  const results = [];
  for (const s of subs) {
    try {
      const n = await syncOne(s);
      await db.from("calendar_subscriptions").update({ last_synced_at: new Date().toISOString(), last_error: null })
        .eq("id", s.id);
      results.push({ id: s.id, events: n });
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      await db.from("calendar_subscriptions").update({ last_synced_at: new Date().toISOString(), last_error: msg })
        .eq("id", s.id);
      results.push({ id: s.id, error: msg });
    }
  }
  return json({ synced: results });
});
