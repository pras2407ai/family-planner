import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/insights.dart';
import '../services/repo.dart';
import '../widgets.dart';

const _catColors = [
  Color(0xFF3F6CDF),
  Color(0xFFE0548C),
  Color(0xFF2E9E6B),
  Color(0xFFF08A24),
  Color(0xFF8E5BD6),
  Color(0xFF15A3B8),
  Color(0xFFB5651D),
  Color(0xFF5D7083),
];

/// Month-end summary: spending breakdown, family planner stats and tips.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.month});
  final DateTime month;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late DateTime _month = monthStart(widget.month);
  MonthlySummary? _s;
  PlannerStats _stats = const PlannerStats();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      // Three months of history spots recurring charges.
      final from = DateTime(_month.year, _month.month - 3);
      final expenses = await Repo.expenses(from, nextMonth(_month));
      final items = await Repo.items();
      final now = DateTime.now();
      final uid = app.uid ?? '';
      bool inMonth(DateTime? d) =>
          d != null && !d.isBefore(_month) && d.isBefore(nextMonth(_month));
      final mine = items.where(
        (i) =>
            i.ownerId == uid ||
            (i.inviteeFor(uid) != null &&
                i.inviteeFor(uid)!.response != 'declined'),
      );
      final groceries = app.family == null
          ? 0
          : (await db
                    .from('grocery_items')
                    .select('id')
                    .eq('family_id', app.family!.id)
                    .eq('checked', false))
                .length;
      _stats = PlannerStats(
        pastDue: mine.where((i) => i.isPastDue(now)).length,
        completedThisMonth: mine
            .where((i) => !i.isOpen && inMonth(i.completedAt))
            .length,
        createdThisMonth: mine.where((i) => inMonth(i.when)).length,
        upcomingWeek: mine
            .where(
              (i) =>
                  i.isOpen &&
                  i.when != null &&
                  i.when!.isAfter(now) &&
                  i.when!.isBefore(now.add(const Duration(days: 7))),
            )
            .length,
        openGroceries: groceries,
      );
      _s = summarize(
        expenses: expenses,
        month: _month,
        names: app.nameMap,
        stats: _stats,
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _card(String title, Widget child) => Card(
    margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  Widget _stat(String label, String value, {Color? color}) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(
        title: Text('${DateFormat.yMMMM().format(_month)} summary'),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () {
              _month = prevMonth(_month);
              _load();
            },
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () {
              _month = nextMonth(_month);
              _load();
            },
          ),
        ],
      ),
      body: _loading || s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _card(
                  'Family spending',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        money(s.total, s.currency),
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (s.changePct != null)
                            '${s.changePct! >= 0 ? '▲' : '▼'} ${s.changePct!.abs().round()}% vs last month '
                                '(${money(s.previousTotal, s.currency)})',
                          '${s.count} expenses',
                          '${money(s.dailyAverage, s.currency)} a day',
                        ].join(' · '),
                      ),
                      if (s.largest != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Biggest: ${money(s.largest!.amount, s.currency)} at '
                            '${s.largest!.merchant} on ${fmtDay(s.largest!.occurredAt)}',
                          ),
                        ),
                      if (s.otherCurrencyCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${s.otherCurrencyCount} expenses in other currencies are not in this total.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                if (s.recommendations.isNotEmpty)
                  _card(
                    'Recommendations',
                    Column(
                      children: s.recommendations
                          .map(
                            (r) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.lightbulb_outline,
                                color: Colors.amber,
                              ),
                              title: Text(r),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                if (s.byCategory.isNotEmpty)
                  _card(
                    'Where the money went',
                    Column(
                      children: [
                        SizedBox(
                          height: 180,
                          child: PieChart(
                            PieChartData(
                              sectionsSpace: 2,
                              centerSpaceRadius: 40,
                              sections: [
                                for (final (i, e)
                                    in s.byCategory.entries.indexed)
                                  PieChartSectionData(
                                    value: e.value,
                                    color: _catColors[i % _catColors.length],
                                    title: s.total == 0
                                        ? ''
                                        : '${(e.value / s.total * 100).round()}%',
                                    radius: 50,
                                    titleStyle: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        for (final (i, e) in s.byCategory.entries.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  color: _catColors[i % _catColors.length],
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(e.key)),
                                if ((s.previousByCategory[e.key] ?? 0) > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      () {
                                        final p = s.previousByCategory[e.key]!;
                                        final ch = ((e.value - p) / p * 100)
                                            .round();
                                        return ch >= 0 ? '+$ch%' : '$ch%';
                                      }(),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ),
                                Text(
                                  money(e.value, s.currency),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                if (s.byPerson.length > 1)
                  _card(
                    'By person',
                    Column(
                      children: s.byPerson.entries
                          .map(
                            (e) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 90,
                                    child: Text(
                                      e.key,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Expanded(
                                    child: LinearProgressIndicator(
                                      value: s.total == 0
                                          ? 0
                                          : e.value / s.total,
                                      minHeight: 10,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(money(e.value, s.currency)),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                if (s.topMerchants.isNotEmpty)
                  _card(
                    'Top places',
                    Column(
                      children: s.topMerchants
                          .map(
                            (e) => Row(
                              children: [
                                Expanded(child: Text(e.key)),
                                Text(money(e.value, s.currency)),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
                if (s.subscriptions.isNotEmpty)
                  _card(
                    'Recurring charges',
                    Column(
                      children: s.subscriptions
                          .map(
                            (e) => Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${e.merchant} (${e.months} months)',
                                  ),
                                ),
                                Text('${money(e.amount, s.currency)}/mo'),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
                _card(
                  'Family planner',
                  Row(
                    children: [
                      _stat(
                        'past due',
                        '${_stats.pastDue}',
                        color: _stats.pastDue > 0
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      _stat('done this month', '${_stats.completedThisMonth}'),
                      _stat('next 7 days', '${_stats.upcomingWeek}'),
                      _stat('to buy', '${_stats.openGroceries}'),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
