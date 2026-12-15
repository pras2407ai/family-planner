import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/reminders.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'item_editor.dart';

/// The home list: what needs a reply, what's past due, today, and next.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});
  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  List<PlanItem> _items = [];
  bool _loading = true;
  bool _showDone = false;
  StreamSubscription<void>? _live;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _live = Repo.itemChanges().listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _load);
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final items = await Repo.items();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
      final uid = app.uid;
      unawaited(
        Reminders.reschedule(
          items
              .where(
                (i) =>
                    i.ownerId == uid ||
                    i.inviteeFor(uid ?? '')?.response == 'accepted',
              )
              .toList(),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = app.uid ?? '';
    final now = DateTime.now();
    final today0 = DateTime(now.year, now.month, now.day);
    final tomorrow0 = today0.add(const Duration(days: 1));
    final week = today0.add(const Duration(days: 8));

    bool involvesMe(PlanItem i) =>
        i.ownerId == uid ||
        (i.inviteeFor(uid) != null &&
            i.inviteeFor(uid)!.response != 'declined');

    final needsReply = _items
        .where((i) => i.isOpen && i.inviteeFor(uid)?.response == 'pending')
        .toList();
    final proposals = _items
        .where(
          (i) =>
              i.isOpen &&
              i.ownerId == uid &&
              i.invitees.any((v) => v.response == 'proposed'),
        )
        .toList();
    final mine = _items.where(involvesMe).toList();
    final pastDue = mine.where((i) => i.isPastDue(now)).toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
    final todayList =
        mine
            .where(
              (i) =>
                  i.isOpen &&
                  !i.isPastDue(now) &&
                  i.when != null &&
                  !i.when!.isBefore(today0) &&
                  i.when!.isBefore(tomorrow0),
            )
            .toList()
          ..sort((a, b) => a.when!.compareTo(b.when!));
    final upcoming =
        mine
            .where(
              (i) =>
                  i.isOpen &&
                  i.when != null &&
                  !i.when!.isBefore(tomorrow0) &&
                  i.when!.isBefore(week),
            )
            .toList()
          ..sort((a, b) => a.when!.compareTo(b.when!));
    final undated = mine.where((i) => i.isOpen && i.when == null).toList();
    final later =
        mine
            .where((i) => i.isOpen && i.when != null && !i.when!.isBefore(week))
            .toList()
          ..sort((a, b) => a.when!.compareTo(b.when!));
    final done = mine.where((i) => !i.isOpen).toList()
      ..sort((a, b) => (b.completedAt ?? now).compareTo(a.completedAt ?? now));

    List<Widget> section(String title, List<PlanItem> list, {Color? color}) =>
        list.isEmpty
        ? []
        : [
            SectionHeader('$title (${list.length})', color: color),
            ...list.map((i) => ItemTile(i, onChanged: _load)),
          ];

    final name = app.me?.displayName;
    return Scaffold(
      appBar: AppBar(
        title: Text(name == null ? 'Today' : 'Hi ${name.split(' ').first}'),
        actions: [
          IconButton(
            tooltip: _showDone ? 'Hide completed' : 'Show completed',
            icon: Icon(
              _showDone ? Icons.visibility_off_outlined : Icons.history,
            ),
            onPressed: () => setState(() => _showDone = !_showDone),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ItemEditor()));
          _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  if (app.family == null)
                    Card(
                      margin: const EdgeInsets.all(12),
                      child: ListTile(
                        leading: const Icon(Icons.group_add_outlined),
                        title: const Text('Set up your family'),
                        subtitle: const Text(
                          'Create a family or join one on the Family tab to share calendars and lists.',
                        ),
                      ),
                    ),
                  ...section(
                    'Needs your reply',
                    needsReply,
                    color: Colors.orange.shade800,
                  ),
                  ...section(
                    'New time proposed',
                    proposals,
                    color: Colors.orange.shade800,
                  ),
                  ...section(
                    'Past due',
                    pastDue,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  ...section('Today', todayList),
                  ...section('Next 7 days', upcoming),
                  ...section('To-dos without a date', undated),
                  ...section('Later', later),
                  if (_showDone)
                    ...section(
                      'Completed or closed',
                      done.take(50).toList(),
                      color: Colors.grey,
                    ),
                  if (needsReply.isEmpty &&
                      pastDue.isEmpty &&
                      todayList.isEmpty &&
                      upcoming.isEmpty &&
                      undated.isEmpty &&
                      later.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(48),
                      child: Text(
                        'Nothing planned. Tap New to add an appointment, reminder or to-do.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
