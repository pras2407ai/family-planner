import 'package:flutter/services.dart';

class PhoneCalendar {
  PhoneCalendar(this.id, this.name, this.account, this.readOnly);
  final String id;
  final String name;
  final String account;
  final bool readOnly;
}

class PhoneEvent {
  PhoneEvent(Map m)
    : eventId = m['eventId'] as String,
      calendarId = m['calendarId'] as String,
      title = m['title'] as String?,
      location = m['location'] as String?,
      description = m['description'] as String?,
      allDay = m['allDay'] as bool? ?? false,
      start = _time(m['begin'] as int, m['allDay'] as bool? ?? false),
      end = _time(m['end'] as int, m['allDay'] as bool? ?? false);

  // All-day events are stored at UTC midnight; show them on that calendar day.
  static DateTime _time(int ms, bool allDay) {
    final u = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return allDay ? DateTime(u.year, u.month, u.day) : u.toLocal();
  }

  final String eventId;
  final String calendarId;
  final String? title;
  final String? location;
  final String? description;
  final bool allDay;
  final DateTime start;
  final DateTime end;
}

class PhoneSms {
  PhoneSms(Map m)
    : address = m['address'] as String? ?? '',
      body = m['body'] as String? ?? '',
      date = m['date'] as int? ?? 0;
  final String address;
  final String body;
  final int date;
}

/// Thin wrapper over the app's own Android code (MainActivity / NativeBridge).
class NativeApi {
  static const _ch = MethodChannel('family_planner/native');

  static Future<String?> timezone() => _ch.invokeMethod<String>('timezone');

  static Future<List<PhoneCalendar>> calendars() async {
    final r =
        await _ch.invokeMethod<List<dynamic>>('listCalendars') ?? const [];
    return r
        .map((e) => e as Map)
        .map(
          (m) => PhoneCalendar(
            m['id'] as String,
            m['name'] as String,
            m['account'] as String? ?? '',
            m['readOnly'] as bool? ?? true,
          ),
        )
        .toList();
  }

  static Future<List<PhoneEvent>> events(
    List<String> calendarIds,
    DateTime from,
    DateTime to,
  ) async {
    final r =
        await _ch.invokeMethod<List<dynamic>>('events', {
          'calendarIds': calendarIds,
          'from': from.millisecondsSinceEpoch,
          'to': to.millisecondsSinceEpoch,
        }) ??
        const [];
    return r.map((e) => PhoneEvent(e as Map)).toList();
  }

  static Future<String?> insertEvent({
    required String calendarId,
    required String title,
    String? description,
    String? location,
    required DateTime start,
    required DateTime end,
    bool allDay = false,
  }) {
    int ms(DateTime d) => allDay
        ? DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch
        : d.millisecondsSinceEpoch;
    return _ch.invokeMethod<String>('insertEvent', {
      'calendarId': calendarId,
      'title': title,
      'description': description,
      'location': location,
      'begin': ms(start),
      'end': allDay
          ? ms(DateTime(end.year, end.month, end.day + (end == start ? 1 : 0)))
          : ms(end),
      'allDay': allDay,
    });
  }

  static Future<List<PhoneSms>> smsInbox(int sinceMs) async {
    final r =
        await _ch.invokeMethod<List<dynamic>>('smsInbox', {'since': sinceMs}) ??
        const [];
    return r.map((e) => PhoneSms(e as Map)).toList();
  }
}
