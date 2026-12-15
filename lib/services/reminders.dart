import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models.dart';
import 'native.dart';

/// Phone notifications for appointments, reminders and to-dos the person
/// owns or has accepted. Rescheduled from scratch whenever items load.
class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final name = await NativeApi.timezone();
      if (name != null) tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      // Falls back to UTC; times still fire at the right instant.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'planner_reminders',
      'Reminders',
      channelDescription: 'Appointments, reminders and to-dos',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static int _id(String itemId, int slot) =>
      (itemId.hashCode & 0x3fffffff) * 2 + slot;

  /// [mine] = items the person owns or accepted.
  static Future<void> reschedule(List<PlanItem> mine) async {
    if (!_ready) return;
    await _plugin.cancelAll();
    final now = DateTime.now();
    var count = 0;
    final upcoming =
        mine
            .where((i) => i.isOpen && i.when != null && i.when!.isAfter(now))
            .toList()
          ..sort((a, b) => a.when!.compareTo(b.when!));
    for (final i in upcoming) {
      if (count > 60) break; // Android caps pending alarms.
      final at = i.when!;
      final early = i.kind == ItemKind.appointment
          ? at.subtract(const Duration(minutes: 30))
          : at;
      if (early.isAfter(now)) {
        await _schedule(
          _id(i.id, 0),
          i.title,
          i.kind == ItemKind.appointment
              ? 'Starts in 30 minutes'
              : '${i.kind.label} due now',
          early,
        );
        count++;
      }
      // A nudge the next morning if it's still open.
      final deadline = i.deadline ?? at;
      final nextMorning = DateTime(
        deadline.year,
        deadline.month,
        deadline.day + 1,
        9,
      );
      await _schedule(
        _id(i.id, 1),
        'Past due: ${i.title}',
        'Mark it done or close it in Family Planner',
        nextMorning,
      );
      count++;
    }
  }

  static Future<void> _schedule(
    int id,
    String title,
    String body,
    DateTime at,
  ) async {
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (_) {
      // Ignore scheduling failures; the in-app list still shows everything.
    }
  }
}
