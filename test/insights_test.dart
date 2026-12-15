import 'package:family_planner/models.dart';
import 'package:family_planner/services/insights.dart';
import 'package:flutter_test/flutter_test.dart';

Expense e(
  double amt,
  String cat,
  DateTime d, {
  String merchant = 'Shop',
  String user = 'a',
}) => Expense(
  id: '${d.millisecondsSinceEpoch}$amt$merchant',
  userId: user,
  amount: amt,
  currency: 'EUR',
  merchant: merchant,
  category: cat,
  occurredAt: d,
  source: 'sms',
);

void main() {
  final nov = DateTime(2026, 11);
  final dec = DateTime(2026, 12);

  test('totals, change and breakdowns', () {
    final xs = [
      e(100, 'Groceries', DateTime(2026, 11, 5)),
      e(50, 'Dining', DateTime(2026, 11, 6)),
      e(120, 'Groceries', DateTime(2026, 12, 3)),
      e(90, 'Dining', DateTime(2026, 12, 4), user: 'b'),
      e(12.99, 'Subscriptions', DateTime(2026, 11, 1), merchant: 'Netflix'),
      e(12.99, 'Subscriptions', DateTime(2026, 12, 1), merchant: 'Netflix'),
    ];
    final s = summarize(
      expenses: xs,
      month: dec,
      names: {'a': 'You', 'b': 'Spouse'},
      now: DateTime(2027, 1, 2),
    );
    expect(s.total, closeTo(222.99, 0.001));
    expect(s.previousTotal, closeTo(162.99, 0.001));
    expect(s.byCategory.keys.first, 'Groceries');
    expect(s.byPerson['Spouse'], 90);
    expect(s.subscriptions.single.merchant, 'Netflix');
    expect(s.recommendations.any((r) => r.contains('rose')), isTrue);
    expect(s.recommendations.any((r) => r.contains('Eating out')), isTrue);
    expect(s.recommendations.any((r) => r.contains('recurring')), isTrue);
  });

  test('past due shows up in recommendations, empty month nudges scanning', () {
    final s = summarize(
      expenses: [],
      month: nov,
      stats: const PlannerStats(pastDue: 2),
    );
    expect(s.total, 0);
    expect(s.recommendations.first, contains('No expenses'));
    expect(
      s.recommendations.any((r) => r.contains('2 items are past due')),
      isTrue,
    );
  });

  test('past due rule', () {
    final now = DateTime(2026, 12, 10, 12);
    PlanItem item({
      DateTime? due,
      String status = 'open',
      bool allDay = false,
    }) => PlanItem(
      id: '1',
      ownerId: 'a',
      kind: ItemKind.todo,
      title: 'x',
      dueAt: due,
      status: status,
      allDay: allDay,
    );
    expect(item(due: DateTime(2026, 12, 10, 9)).isPastDue(now), isTrue);
    expect(
      item(due: DateTime(2026, 12, 10, 9), status: 'completed').isPastDue(now),
      isFalse,
    );
    expect(item(due: DateTime(2026, 12, 10, 18)).isPastDue(now), isFalse);
    expect(
      item(due: DateTime(2026, 12, 10), allDay: true).isPastDue(now),
      isFalse,
    );
    expect(
      item(due: DateTime(2026, 12, 9), allDay: true).isPastDue(now),
      isTrue,
    );
    expect(item().isPastDue(now), isFalse);
  });
}
