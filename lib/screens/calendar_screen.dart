import 'package:material_ui/material_ui.dart';
import 'package:table_calendar/table_calendar.dart';

import '../models.dart';
import '../services/calendar_sync.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'item_editor.dart';

/// One entry on the family calendar: a planner item or a phone-calendar event.
class _Entry {
  _Entry.item(PlanItem this.item)
    : event = null,
      userId = item.ownerId,
      start = item.when!,
      end = item.endsAt ?? item.when!,
      allDay = item.allDay;
  _Entry.event(CalendarEventRow this.event)
    : item = null,
      userId = event.userId,
      start = event.startsAt,
      end = event.endsAt,
      allDay = event.allDay;
  final PlanItem? item;
  final CalendarEventRow? event;
  final String userId;
  final DateTime start;
  final DateTime end;
  final bool allDay;
}

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _focused = DateTime.now();
  DateTime _selected = DateTime.now();
  CalendarFormat _format = CalendarFormat.month;
  final Map<DateTime, List<_Entry>> _byDay = {};
  final Set<String> _hidden = {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  DateTime _key(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _load({bool syncPhone = false}) async {
    setState(() => _loading = true);
    try {
      if (syncPhone) await CalendarSync.sync();
      final from = DateTime(_focused.year, _focused.month - 1, 20);
      final to = DateTime(_focused.year, _focused.month + 1, 12);
      final items = await Repo.items(from: from, to: to);
      final events = await Repo.familyEvents(from, to);
      final uid = app.uid;
      _byDay.clear();
      void add(_Entry e) {
        // Multi-day entries show on each day they cover.
        var d = _key(e.start);
        final last = _key(
          e.allDay ? e.end.subtract(const Duration(minutes: 1)) : e.end,
        );
        var guard = 0;
        do {
          _byDay.putIfAbsent(d, () => []).add(e);
          d = d.add(const Duration(days: 1));
        } while (!d.isAfter(last) && guard++ < 31);
      }

      for (final i in items) {
        if (i.inviteeFor(uid ?? '')?.response == 'declined') continue;
        if (i.status == 'closed') continue;
        add(_Entry.item(i));
      }
      for (final e in events) {
        add(_Entry.event(e));
      }
      for (final l in _byDay.values) {
        l.sort(
          (a, b) => a.allDay != b.allDay
              ? (a.allDay ? -1 : 1)
              : a.start.compareTo(b.start),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_Entry> _entries(DateTime day) => (_byDay[_key(day)] ?? const [])
      .where((e) => !_hidden.contains(e.userId))
      .toList();

  @override
  Widget build(BuildContext context) {
    final members = app.members.values.toList();
    final dayEntries = _entries(_selected);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family calendar'),
        actions: [
          IconButton(
            tooltip: 'Sync my phone calendar',
            icon: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            onPressed: _loading ? null : () => _load(syncPhone: true),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ItemEditor(initialDay: _selected),
            ),
          );
          _load();
        },
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          if (members.length > 1)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: members
                    .map(
                      (p) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FilterChip(
                          avatar: PersonAvatar(p.id, radius: 10),
                          label: Text(p.id == app.uid ? 'Me' : p.displayName),
                          selected: !_hidden.contains(p.id),
                          onSelected: (v) => setState(
                            () => v ? _hidden.remove(p.id) : _hidden.add(p.id),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          TableCalendar<_Entry>(
            firstDay: DateTime(2020),
            lastDay: DateTime(2100),
            focusedDay: _focused,
            calendarFormat: _format,
            startingDayOfWeek: StartingDayOfWeek.monday,
            selectedDayPredicate: (d) => isSameDay(d, _selected),
            eventLoader: _entries,
            onDaySelected: (s, f) => setState(() {
              _selected = s;
              _focused = f;
            }),
            onFormatChanged: (f) => setState(() => _format = f),
            onPageChanged: (f) {
              _focused = f;
              _load();
            },
            calendarBuilders: CalendarBuilders(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return null;
                final people = events.map((e) => e.userId).toSet().take(4);
                return Positioned(
                  bottom: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: people
                        .map(
                          (u) => Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: colorFor(u),
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: dayEntries.isEmpty
                ? Center(child: Text('Nothing on ${fmtDay(_selected)}'))
                : ListView(
                    padding: const EdgeInsets.only(bottom: 88),
                    children: dayEntries.map((e) {
                      if (e.item != null)
                        return ItemTile(e.item!, onChanged: _load);
                      final ev = e.event!;
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: ListTile(
                          leading: PersonAvatar(ev.userId),
                          title: Text(ev.title.isEmpty ? 'Busy' : ev.title),
                          subtitle: Text(
                            [
                              ev.allDay
                                  ? 'All day'
                                  : '${fmtTime(ev.startsAt)} – ${fmtTime(ev.endsAt)}',
                              app.nameOf(ev.userId),
                              if (ev.location != null &&
                                  ev.location!.isNotEmpty)
                                ev.location!,
                            ].join(' · '),
                          ),
                          trailing: const Tooltip(
                            message: 'From phone calendar',
                            child: Icon(Icons.phone_android, size: 18),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}
