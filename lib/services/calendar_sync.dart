import 'package:device_calendar/device_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import 'repo.dart';

/// Copies events from the phone's calendars (Google, Outlook, Samsung...)
/// into the family's shared view, and adds planner appointments to the phone.
class CalendarSync {
  static final _plugin = DeviceCalendarPlugin();
  static const _prefKey = 'calendar_sync_ids';
  static const _enabledKey = 'calendar_sync_enabled';
  static const _writeKey = 'calendar_write_id';

  static Future<bool> ensurePermission() async {
    final has = await _plugin.hasPermissions();
    if (has.data == true) return true;
    final req = await _plugin.requestPermissions();
    return req.data == true;
  }

  static Future<List<Calendar>> calendars() async {
    if (!await ensurePermission()) return [];
    final r = await _plugin.retrieveCalendars();
    return r.data?.toList() ?? [];
  }

  static Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_enabledKey) ?? false;

  static Future<Set<String>> selectedIds() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_prefKey) ?? []).toSet();
  }

  static Future<void> setSelection(Set<String> ids, bool enabled) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_prefKey, ids.toList());
    await p.setBool(_enabledKey, enabled);
    if (!enabled || ids.isEmpty) {
      await db.from('calendar_events').delete().eq('user_id', app.uid!);
    }
  }

  static Future<String?> writeCalendarId() async =>
      (await SharedPreferences.getInstance()).getString(_writeKey);

  static Future<void> setWriteCalendarId(String? id) async {
    final p = await SharedPreferences.getInstance();
    if (id == null) {
      await p.remove(_writeKey);
    } else {
      await p.setString(_writeKey, id);
    }
  }

  /// Uploads the next 90 days (and last 14) of the selected calendars.
  /// Returns the number of events shared.
  static Future<int> sync() async {
    final uid = app.uid;
    if (uid == null || !await isEnabled()) return 0;
    if (!await ensurePermission()) return 0;
    final ids = await selectedIds();
    if (ids.isEmpty) return 0;

    final from = DateTime.now().subtract(const Duration(days: 14));
    final to = DateTime.now().add(const Duration(days: 90));
    final cals = {for (final c in await calendars()) c.id: c};
    final rows = <Map<String, dynamic>>[];
    for (final id in ids) {
      final cal = cals[id];
      if (cal == null) continue;
      final r = await _plugin.retrieveEvents(
        id,
        RetrieveEventsParams(startDate: from, endDate: to),
      );
      for (final e in r.data ?? const <Event>[]) {
        if (e.start == null || e.end == null) continue;
        // Skip copies of our own planner items so they don't show twice.
        if ((e.description ?? '').contains('[Family Planner]')) continue;
        rows.add({
          'user_id': uid,
          'source_id': '${cal.id}:${e.eventId}:${e.start!.millisecondsSinceEpoch}',
          'calendar_name': cal.name ?? '',
          'title': e.title ?? 'Busy',
          'location': e.location,
          'starts_at': e.start!.toUtc().toIso8601String(),
          'ends_at': e.end!.toUtc().toIso8601String(),
          'all_day': e.allDay ?? false,
          'synced_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }
    // Replace this person's window with the fresh copy.
    await db
        .from('calendar_events')
        .delete()
        .eq('user_id', uid)
        .gte('ends_at', from.toUtc().toIso8601String());
    for (var i = 0; i < rows.length; i += 200) {
      await db.from('calendar_events').upsert(
            rows.sublist(i, i + 200 > rows.length ? rows.length : i + 200),
            onConflict: 'user_id,source_id',
          );
    }
    return rows.length;
  }

  /// Puts an accepted appointment into the phone calendar the person chose.
  static Future<bool> addToPhone(PlanItem item) async {
    final calId = await writeCalendarId();
    if (calId == null || item.startsAt == null) return false;
    if (!await ensurePermission()) return false;
    final start = item.startsAt!;
    final end = item.endsAt ?? start.add(const Duration(hours: 1));
    final ev = Event(
      calId,
      title: item.title,
      description: '${item.notes ?? ''}\n[Family Planner]'.trim(),
      start: start,
      end: end,
      allDay: item.allDay,
    )..location = item.location;
    final r = await _plugin.createOrUpdateEvent(ev);
    return r?.isSuccess ?? false;
  }
}
