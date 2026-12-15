import '../models.dart';

class PlannerStats {
  const PlannerStats({
    this.pastDue = 0,
    this.completedThisMonth = 0,
    this.createdThisMonth = 0,
    this.upcomingWeek = 0,
    this.openGroceries = 0,
  });
  final int pastDue;
  final int completedThisMonth;
  final int createdThisMonth;
  final int upcomingWeek;
  final int openGroceries;
}

class Subscription {
  Subscription(this.merchant, this.amount, this.months);
  final String merchant;
  final double amount;
  final int months;
}

class MonthlySummary {
  MonthlySummary({
    required this.month,
    required this.currency,
    required this.total,
    required this.previousTotal,
    required this.byCategory,
    required this.previousByCategory,
    required this.byPerson,
    required this.topMerchants,
    required this.count,
    required this.dailyAverage,
    required this.largest,
    required this.subscriptions,
    required this.otherCurrencyCount,
    required this.recommendations,
  });

  final DateTime month;
  final String currency;
  final double total;
  final double previousTotal;
  final Map<String, double> byCategory;
  final Map<String, double> previousByCategory;
  final Map<String, double> byPerson;
  final List<MapEntry<String, double>> topMerchants;
  final int count;
  final double dailyAverage;
  final Expense? largest;
  final List<Subscription> subscriptions;
  final int otherCurrencyCount;
  final List<String> recommendations;

  double? get changePct =>
      previousTotal <= 0 ? null : (total - previousTotal) / previousTotal * 100;
}

DateTime monthStart(DateTime d) => DateTime(d.year, d.month);
DateTime nextMonth(DateTime d) => DateTime(d.year, d.month + 1);
DateTime prevMonth(DateTime d) => DateTime(d.year, d.month - 1);

bool _inMonth(DateTime t, DateTime month) =>
    !t.isBefore(monthStart(month)) && t.isBefore(nextMonth(month));

Map<String, double> _sumBy(Iterable<Expense> xs, String Function(Expense) key) {
  final out = <String, double>{};
  for (final e in xs) {
    out[key(e)] = (out[key(e)] ?? 0) + e.amount;
  }
  final sorted = out.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return Map.fromEntries(sorted);
}

String _norm(String merchant) =>
    merchant.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Merchants charged a similar amount in at least 2 different months.
List<Subscription> detectSubscriptions(List<Expense> history, DateTime month) {
  final byMerchant = <String, List<Expense>>{};
  for (final e in history) {
    if (e.merchant.isEmpty || e.merchant == 'Unknown') continue;
    if (e.category == 'Groceries' ||
        e.category == 'Dining' ||
        e.category == 'Transport') {
      continue;
    }
    byMerchant.putIfAbsent(_norm(e.merchant), () => []).add(e);
  }
  final subs = <Subscription>[];
  for (final list in byMerchant.values) {
    final current = list.where((e) => _inMonth(e.occurredAt, month)).toList();
    if (current.isEmpty) continue;
    final ref = current.first.amount;
    final months = <String>{};
    for (final e in list) {
      if ((e.amount - ref).abs() <= ref * 0.1 + 0.01) {
        months.add('${e.occurredAt.year}-${e.occurredAt.month}');
      }
    }
    if (months.length >= 2)
      subs.add(Subscription(current.first.merchant, ref, months.length));
  }
  subs.sort((a, b) => b.amount.compareTo(a.amount));
  return subs;
}

String money(double v, String currency) {
  final sym = switch (currency) {
    'EUR' => '€',
    'INR' => '₹',
    'USD' => r'$',
    'GBP' => '£',
    _ => '$currency ',
  };
  final s = v >= 1000 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  return '$sym$s';
}

/// Builds the month-end dashboard: totals, breakdowns and plain-language tips.
MonthlySummary summarize({
  required List<Expense> expenses,
  required DateTime month,
  Map<String, String> names = const {},
  PlannerStats stats = const PlannerStats(),
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final counts = <String, int>{};
  for (final e in expenses) {
    counts[e.currency] = (counts[e.currency] ?? 0) + 1;
  }
  final currency = counts.isEmpty
      ? 'EUR'
      : (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;
  final same = expenses.where((e) => e.currency == currency).toList();

  final cur = same.where((e) => _inMonth(e.occurredAt, month)).toList();
  final prev = same
      .where((e) => _inMonth(e.occurredAt, prevMonth(month)))
      .toList();
  final otherCurrency = expenses
      .where((e) => e.currency != currency && _inMonth(e.occurredAt, month))
      .length;

  final total = cur.fold<double>(0, (s, e) => s + e.amount);
  final prevTotal = prev.fold<double>(0, (s, e) => s + e.amount);
  final byCat = _sumBy(cur, (e) => e.category);
  final prevByCat = _sumBy(prev, (e) => e.category);
  final byPerson = _sumBy(cur, (e) => names[e.userId] ?? 'Family member');
  final merchants = _sumBy(
    cur.where((e) => e.merchant.isNotEmpty && e.merchant != 'Unknown'),
    (e) => e.merchant,
  ).entries.take(5).toList();

  final isCurrentMonth = month.year == today.year && month.month == today.month;
  final daysElapsed = isCurrentMonth
      ? today.day
      : nextMonth(month).subtract(const Duration(days: 1)).day;
  final daily = daysElapsed == 0 ? 0.0 : total / daysElapsed;

  Expense? largest;
  for (final e in cur) {
    if (largest == null || e.amount > largest.amount) largest = e;
  }

  final subs = detectSubscriptions(same, month);
  final recs = <String>[];

  if (cur.isEmpty) {
    recs.add(
      'No expenses recorded this month yet. Turn on message scanning on the '
      'Expenses tab, or add expenses by hand.',
    );
  } else {
    if (isCurrentMonth) {
      final daysInMonth = nextMonth(month)
          .subtract(const Duration(days: 1))
          .day;
      final projected = daily * daysInMonth;
      if (prevTotal > 0 && projected > prevTotal * 1.1) {
        recs.add(
          'At this pace you will spend about ${money(projected, currency)} this month, '
          '${((projected / prevTotal - 1) * 100).round()}% more than last month.',
        );
      }
    }
    final change = prevTotal <= 0
        ? null
        : (total - prevTotal) / prevTotal * 100;
    if (!isCurrentMonth && change != null && change > 10) {
      recs.add('Spending rose ${change.round()}% compared with last month.');
    } else if (!isCurrentMonth && change != null && change < -10) {
      recs.add(
        'Nice work: spending fell ${(-change).round()}% compared with last month.',
      );
    }

    // Biggest category jump.
    String? jumpCat;
    double jump = 0;
    byCat.forEach((cat, v) {
      final p = prevByCat[cat] ?? 0;
      if (p > 0 && v - p > jump && v > p * 1.25) {
        jump = v - p;
        jumpCat = cat;
      }
    });
    if (jumpCat != null && jump > total * 0.05) {
      recs.add(
        '$jumpCat went up by ${money(jump, currency)} versus last month. '
        'Worth a look at what changed.',
      );
    }

    final dining = byCat['Dining'] ?? 0;
    final groceries = byCat['Groceries'] ?? 0;
    if (total > 0 && dining / total > 0.15) {
      recs.add(
        'Eating out and takeaway were ${(dining / total * 100).round()}% of spending. '
        'Planning a few more home meals on the grocery list could cut this.',
      );
    } else if (groceries > 0 && dining > groceries) {
      recs.add('You spent more on eating out than on groceries this month.');
    }

    final small = cur
        .where((e) => e.amount < (currency == 'INR' ? 300 : 10))
        .toList();
    if (small.length >= 15) {
      final s = small.fold<double>(0, (a, e) => a + e.amount);
      recs.add(
        '${small.length} small purchases added up to ${money(s, currency)}.',
      );
    }

    if (subs.isNotEmpty) {
      final s = subs.fold<double>(0, (a, e) => a + e.amount);
      recs.add(
        '${subs.length} recurring charge${subs.length == 1 ? '' : 's'} '
        '(${subs.take(3).map((e) => e.merchant).join(', ')}) cost ${money(s, currency)} a month. '
        'Cancel any you no longer use.',
      );
    }

    final cash = byCat['Cash'] ?? 0;
    if (total > 0 && cash / total > 0.2) {
      recs.add(
        '${(cash / total * 100).round()}% went to cash withdrawals, which the app '
        'cannot break down. Log big cash spends by hand to keep the picture complete.',
      );
    }

    final other = byCat['Other'] ?? 0;
    if (total > 0 && other / total > 0.3) {
      recs.add(
        '${(other / total * 100).round()}% of spending is uncategorised. Tap those '
        'expenses to set a category and the breakdown gets sharper.',
      );
    }
  }

  if (stats.pastDue > 0) {
    recs.add(
      '${stats.pastDue} item${stats.pastDue == 1 ? ' is' : 's are'} past due. '
      'Close, complete or reschedule them so the family list stays accurate.',
    );
  }
  if (stats.openGroceries >= 15) {
    recs.add(
      'The grocery list has ${stats.openGroceries} open items. One bigger shop '
      'usually costs less than several small top-ups.',
    );
  }

  return MonthlySummary(
    month: monthStart(month),
    currency: currency,
    total: total,
    previousTotal: prevTotal,
    byCategory: byCat,
    previousByCategory: prevByCat,
    byPerson: byPerson,
    topMerchants: merchants,
    count: cur.length,
    dailyAverage: daily,
    largest: largest,
    subscriptions: subs,
    otherCurrencyCount: otherCurrency,
    recommendations: recs,
  );
}
