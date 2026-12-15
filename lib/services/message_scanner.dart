import 'dart:convert';

import 'package:another_telephony/telephony.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'expense_parser.dart';
import 'repo.dart';

class ScanResult {
  ScanResult(this.found, this.added);
  final int found;
  final int added;
}

/// Finds spending in SMS from banks/cards/UPI and in notifications posted by
/// banking or payment apps. Everything is parsed on the phone; only the
/// detected expense (amount, merchant, date and the message line) is saved.
class MessageScanner {
  static const _native = MethodChannel('family_planner/notifications');
  static const _smsEnabled = 'scan_sms_enabled';
  static const _lastSms = 'scan_sms_last';

  static Future<bool> smsEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_smsEnabled) ?? false;

  static Future<bool> enableSms() async {
    final status = await Permission.sms.request();
    final ok = status.isGranted;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_smsEnabled, ok);
    return ok;
  }

  static Future<void> disableSms() async =>
      (await SharedPreferences.getInstance()).setBool(_smsEnabled, false);

  static Future<bool> notificationAccess() async {
    try {
      return await _native.invokeMethod<bool>('isEnabled') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> openNotificationAccessSettings() async {
    try {
      await _native.invokeMethod('openSettings');
    } on PlatformException {
      // ignore
    }
  }

  /// Scans SMS received since the last scan (first run: last 90 days).
  static Future<ScanResult> scanSms({int firstRunDays = 90}) async {
    if (!await smsEnabled()) return ScanResult(0, 0);
    if (!await Permission.sms.isGranted) return ScanResult(0, 0);
    final p = await SharedPreferences.getInstance();
    final since = p.getInt(_lastSms) ??
        DateTime.now().subtract(Duration(days: firstRunDays)).millisecondsSinceEpoch;
    final msgs = await Telephony.instance.getInboxSms(
      columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      filter: SmsFilter.where(SmsColumn.DATE).greaterThan(since.toString()),
      sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
    );
    final parsed = <ParsedExpense>[];
    var newest = since;
    for (final m in msgs) {
      final date = m.date ?? 0;
      if (date > newest) newest = date;
      final e = ExpenseParser.parse(
        m.body ?? '',
        receivedAt: DateTime.fromMillisecondsSinceEpoch(date),
        sender: m.address ?? '',
      );
      if (e != null) parsed.add(e);
    }
    final added = await Repo.importParsed(parsed, 'sms');
    await p.setInt(_lastSms, newest);
    return ScanResult(parsed.length, added);
  }

  /// Reads notifications the Android listener saved while the app was closed.
  static Future<ScanResult> drainNotifications() async {
    List<dynamic> raw;
    try {
      raw = await _native.invokeMethod<List<dynamic>>('drain') ?? const [];
    } on PlatformException {
      return ScanResult(0, 0);
    } on MissingPluginException {
      return ScanResult(0, 0);
    }
    final parsed = <ParsedExpense>[];
    for (final r in raw) {
      final m = jsonDecode(r as String) as Map<String, dynamic>;
      final text = '${m['title'] ?? ''}. ${m['text'] ?? ''}';
      final e = ExpenseParser.parse(
        text,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(m['time'] as int),
        sender: m['app'] as String? ?? '',
      );
      if (e != null) parsed.add(e);
    }
    final added = await Repo.importParsed(parsed, 'notification');
    return ScanResult(parsed.length, added);
  }

  static Future<ScanResult> scanAll() async {
    final a = await scanSms();
    final b = await drainNotifications();
    return ScanResult(a.found + b.found, a.added + b.added);
  }
}
