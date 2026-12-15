import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/repo.dart';
import '../widgets.dart';

class ItemEditor extends StatefulWidget {
  const ItemEditor({super.key, this.existing, this.initialDay});
  final PlanItem? existing;
  final DateTime? initialDay;
  @override
  State<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<ItemEditor> {
  late ItemKind _kind;
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _location = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  bool _allDay = false;
  bool _private = false;
  bool _hasDate = true;
  final Set<String> _invitees = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _kind = e.kind;
      _title.text = e.title;
      _notes.text = e.notes ?? '';
      _location.text = e.location ?? '';
      _start = e.kind == ItemKind.appointment ? e.startsAt : e.dueAt;
      _end = e.endsAt;
      _allDay = e.allDay;
      _private = e.isPrivate;
      _hasDate = _start != null;
      _invitees.addAll(e.invitees.map((i) => i.userId));
    } else {
      _kind = ItemKind.appointment;
      final base = widget.initialDay ?? DateTime.now();
      final now = DateTime.now();
      _start = DateTime(base.year, base.month, base.day, now.hour + 1);
      _end = _start!.add(const Duration(hours: 1));
    }
  }

  Future<DateTime?> _pick(DateTime? current) async {
    final init = current ?? DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null) return null;
    if (_allDay) return DateTime(d.year, d.month, d.day, 9);
    if (!mounted) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(init),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      toast(context, 'Give it a title.');
      return;
    }
    final isAppt = _kind == ItemKind.appointment;
    if (isAppt && _start == null) {
      toast(context, 'Appointments need a start time.');
      return;
    }
    var end = _end;
    if (isAppt && (end == null || !end.isAfter(_start!))) {
      end = _start!.add(const Duration(hours: 1));
    }
    setState(() => _saving = true);
    try {
      await Repo.saveItem(
        id: widget.existing?.id,
        kind: _kind,
        title: _title.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        location: _location.text.trim().isEmpty ? null : _location.text.trim(),
        startsAt: isAppt ? _start : null,
        endsAt: isAppt ? end : null,
        dueAt: !isAppt && _hasDate ? _start : null,
        allDay: _allDay,
        isPrivate: _private,
        invitees: _invitees,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAppt = _kind == ItemKind.appointment;
    final others = app.others;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing == null ? 'New ${_kind.label.toLowerCase()}' : 'Edit',
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<ItemKind>(
            segments: ItemKind.values
                .map(
                  (k) => ButtonSegment(
                    value: k,
                    label: Text(k.label),
                    icon: Icon(kindIcon(k)),
                  ),
                )
                .toList(),
            selected: {_kind},
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              if (_kind == ItemKind.appointment && _start == null) {
                _start = DateTime.now().add(const Duration(hours: 1));
                _hasDate = true;
              }
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: widget.existing == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: switch (_kind) {
                ItemKind.appointment => 'What is it? (e.g. Dentist for Mia)',
                ItemKind.reminder => 'Remind about… (e.g. Pay school fees)',
                ItemKind.todo => 'To-do (e.g. Book swimming class)',
              },
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (!isAppt)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Has a due date'),
              value: _hasDate,
              onChanged: (v) => setState(() {
                _hasDate = v;
                _start ??= DateTime.now().add(const Duration(hours: 1));
              }),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('All day'),
            value: _allDay,
            onChanged: (isAppt || _hasDate)
                ? (v) => setState(() => _allDay = v)
                : null,
          ),
          if (isAppt || _hasDate)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(isAppt ? 'Starts' : 'Due'),
              trailing: Text(
                _start == null
                    ? 'Pick'
                    : (_allDay ? fmtDay(_start!) : fmtDayTime(_start!)),
              ),
              onTap: () async {
                final d = await _pick(_start);
                if (d != null) {
                  setState(() {
                    final len = (_end != null && _start != null)
                        ? _end!.difference(_start!)
                        : const Duration(hours: 1);
                    _start = d;
                    _end = d.add(
                      len.isNegative ? const Duration(hours: 1) : len,
                    );
                  });
                }
              },
            ),
          if (isAppt)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_outlined),
              title: const Text('Ends'),
              trailing: Text(
                _end == null
                    ? 'Pick'
                    : (_allDay ? fmtDay(_end!) : fmtDayTime(_end!)),
              ),
              onTap: () async {
                final d = await _pick(_end ?? _start);
                if (d != null) setState(() => _end = d);
              },
            ),
          if (isAppt) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _location,
              decoration: const InputDecoration(
                labelText: 'Where (optional)',
                prefixIcon: Icon(Icons.place_outlined),
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text('Invite', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          if (others.isEmpty)
            const Text('Add family members on the Family tab to invite them.')
          else
            Wrap(
              spacing: 8,
              children: others
                  .map(
                    (p) => FilterChip(
                      avatar: PersonAvatar(p.id, radius: 10),
                      label: Text(p.displayName),
                      selected: _invitees.contains(p.id),
                      onSelected: (v) => setState(
                        () => v ? _invitees.add(p.id) : _invitees.remove(p.id),
                      ),
                    ),
                  )
                  .toList(),
            ),
          const SizedBox(height: 4),
          Text(
            'Invited people can accept, decline or propose another time.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Private'),
            subtitle: const Text(
              'Only you and the people you invite can see it',
            ),
            value: _private,
            onChanged: (v) => setState(() => _private = v),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_invitees.isEmpty ? 'Save' : 'Save and send invites'),
            ),
          ),
        ],
      ),
    );
  }
}
