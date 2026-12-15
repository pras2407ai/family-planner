import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/calendar_sync.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'item_editor.dart';

class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({super.key, required this.itemId});
  final String itemId;
  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  PlanItem? _item;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final i = await Repo.item(widget.itemId);
    if (mounted) {
      setState(() {
        _item = i;
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() f, [String? done]) async {
    try {
      await f();
      if (mounted && done != null) toast(context, done);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _propose(PlanItem item) async {
    final base = item.when ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (t == null || !mounted) return;
    final start = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    final len = (item.endsAt != null && item.startsAt != null)
        ? item.endsAt!.difference(item.startsAt!)
        : const Duration(hours: 1);
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Propose ${fmtDayTime(start)}'),
        content: TextField(
          controller: note,
          decoration: const InputDecoration(labelText: 'Message (optional)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => Repo.respond(
        item.id,
        'proposed',
        proposedStart: start,
        proposedEnd: item.kind == ItemKind.appointment ? start.add(len) : null,
        note: note.text.trim().isEmpty ? null : note.text.trim(),
      ),
      'Proposal sent',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final item = _item;
    if (item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This item was deleted.')),
      );
    }
    final uid = app.uid ?? '';
    final mine = item.ownerId == uid;
    final myInv = item.inviteeFor(uid);
    final scheme = Theme.of(context).colorScheme;
    final pastDue = item.isPastDue();

    return Scaffold(
      appBar: AppBar(
        title: Text(item.kind.label),
        actions: [
          if (mine)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ItemEditor(existing: item)),
                );
                _load();
              },
            ),
          if (mine)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Delete this?'),
                    content: const Text(
                      'It will be removed for everyone invited.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await Repo.deleteItem(item.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (pastDue)
            Card(
              color: scheme.errorContainer,
              child: ListTile(
                leading: Icon(
                  Icons.warning_amber,
                  color: scheme.onErrorContainer,
                ),
                title: Text(
                  'Past due',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                subtitle: Text(
                  'It stays here until it is completed or closed.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ),
          Text(item.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: Text(whenLabel(item)),
          ),
          if (item.location != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined),
              title: Text(item.location!),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: PersonAvatar(item.ownerId),
            title: Text('Created by ${app.nameOf(item.ownerId)}'),
            subtitle: Text(
              item.isPrivate ? 'Private' : 'Visible to the family',
            ),
          ),
          if (item.notes != null) ...[
            const SizedBox(height: 8),
            Text(item.notes!),
          ],
          if (!item.isOpen)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${item.status == 'closed' ? 'Closed' : 'Completed'}'
                '${item.completedAt != null ? ' on ${fmtDayTime(item.completedAt!)}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          if (item.invitees.isNotEmpty) ...[
            const SectionHeader('Invited'),
            ...item.invitees.map(
              (v) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: PersonAvatar(v.userId),
                title: Text(app.nameOf(v.userId)),
                subtitle: Text(
                  [
                    responseLabel(v.response),
                    if (v.proposedStart != null) fmtDayTime(v.proposedStart!),
                    if (v.note != null) '"${v.note}"',
                  ].join(' · '),
                ),
                trailing:
                    (mine &&
                        v.response == 'proposed' &&
                        v.proposedStart != null)
                    ? TextButton(
                        onPressed: () => _run(
                          () => Repo.acceptProposal(item, v),
                          'Time updated',
                        ),
                        child: const Text('Use this time'),
                      )
                    : Icon(
                        Icons.circle,
                        size: 12,
                        color: responseColor(v.response),
                      ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (myInv != null && item.isOpen) ...[
            Text(
              'Your reply: ${responseLabel(myInv.response)}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _run(() async {
                    await Repo.respond(item.id, 'accepted');
                    if (item.kind == ItemKind.appointment)
                      await CalendarSync.addToPhone(item);
                  }, 'Accepted'),
                  icon: const Icon(Icons.check),
                  label: const Text('Accept'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _run(() => Repo.respond(item.id, 'declined'), 'Declined'),
                  icon: const Icon(Icons.close),
                  label: const Text('Decline'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _propose(item),
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('Propose new time'),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (mine || myInv?.response == 'accepted')
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (item.isOpen && item.kind != ItemKind.appointment)
                  FilledButton.tonalIcon(
                    onPressed: () => _run(
                      () => Repo.setStatus(item.id, 'completed'),
                      'Marked done',
                    ),
                    icon: const Icon(Icons.done_all),
                    label: const Text('Mark completed'),
                  ),
                if (item.isOpen)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _run(() => Repo.setStatus(item.id, 'closed'), 'Closed'),
                    icon: const Icon(Icons.archive_outlined),
                    label: Text(
                      item.kind == ItemKind.appointment
                          ? 'Close (done or cancelled)'
                          : 'Close',
                    ),
                  ),
                if (!item.isOpen)
                  OutlinedButton.icon(
                    onPressed: () =>
                        _run(() => Repo.setStatus(item.id, 'open'), 'Reopened'),
                    icon: const Icon(Icons.undo),
                    label: const Text('Reopen'),
                  ),
                if (item.kind == ItemKind.appointment && item.isOpen)
                  OutlinedButton.icon(
                    onPressed: () => _run(() async {
                      final ok = await CalendarSync.addToPhone(item);
                      if (!ok && context.mounted) {
                        toast(
                          context,
                          'Choose a phone calendar on the Family tab first.',
                        );
                      }
                    }, null),
                    icon: const Icon(Icons.phone_android),
                    label: const Text('Add to phone calendar'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
