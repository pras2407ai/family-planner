import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'screens/item_detail.dart';
import 'services/repo.dart';

const personColors = [
  Color(0xFF3F6CDF),
  Color(0xFFE0548C),
  Color(0xFF2E9E6B),
  Color(0xFFF08A24),
  Color(0xFF8E5BD6),
  Color(0xFF15A3B8),
  Color(0xFFB5651D),
  Color(0xFF5D7083),
];

Color colorFor(String userId) {
  final ids = app.members.keys.toList()..sort();
  final i = ids.indexOf(userId);
  return personColors[(i < 0 ? userId.hashCode : i) % personColors.length];
}

final _time = DateFormat.jm();
final _day = DateFormat('EEE d MMM');
final _dayTime = DateFormat('EEE d MMM, h:mm a');

String fmtTime(DateTime d) => _time.format(d);
String fmtDay(DateTime d) => _day.format(d);
String fmtDayTime(DateTime d) => _dayTime.format(d);

String whenLabel(PlanItem i) {
  final w = i.when;
  if (w == null) return 'No date';
  if (i.allDay) return fmtDay(w);
  if (i.kind == ItemKind.appointment && i.endsAt != null) {
    final sameDay = i.endsAt!.day == w.day && i.endsAt!.month == w.month;
    return sameDay
        ? '${fmtDayTime(w)} – ${fmtTime(i.endsAt!)}'
        : '${fmtDayTime(w)} – ${fmtDayTime(i.endsAt!)}';
  }
  return fmtDayTime(w);
}

IconData kindIcon(ItemKind k) => switch (k) {
  ItemKind.appointment => Icons.event,
  ItemKind.reminder => Icons.notifications_active_outlined,
  ItemKind.todo => Icons.check_circle_outline,
};

class PersonAvatar extends StatelessWidget {
  const PersonAvatar(this.userId, {super.key, this.radius = 14});
  final String userId;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = app.members[userId];
    return CircleAvatar(
      radius: radius,
      backgroundColor: colorFor(userId),
      child: Text(
        p?.initials ?? '?',
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String responseLabel(String r) => switch (r) {
  'accepted' => 'Accepted',
  'declined' => 'Declined',
  'proposed' => 'Proposed a new time',
  _ => 'Waiting for reply',
};

Color responseColor(String r) => switch (r) {
  'accepted' => Colors.green,
  'declined' => Colors.red,
  'proposed' => Colors.orange,
  _ => Colors.grey,
};

class ItemTile extends StatelessWidget {
  const ItemTile(this.item, {super.key, this.onChanged});
  final PlanItem item;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final pastDue = item.isPastDue();
    final done = !item.isOpen;
    final scheme = Theme.of(context).colorScheme;
    final mine = item.ownerId == app.uid;
    final myInv = item.inviteeFor(app.uid ?? '');
    final subtitle = <String>[
      whenLabel(item),
      if (!mine) 'from ${app.nameOf(item.ownerId)}',
      if (item.invitees.isNotEmpty) '${item.invitees.length} invited',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: pastDue
            ? BorderSide(color: scheme.error, width: 1.2)
            : BorderSide.none,
      ),
      child: ListTile(
        leading:
            (item.kind != ItemKind.appointment &&
                (mine || myInv?.response == 'accepted'))
            ? Checkbox(
                value: done,
                onChanged: (_) async {
                  await Repo.setStatus(item.id, done ? 'open' : 'completed');
                  onChanged?.call();
                },
              )
            : Icon(kindIcon(item.kind), color: colorFor(item.ownerId)),
        title: Text(
          item.title,
          style: TextStyle(
            decoration: done ? TextDecoration.lineThrough : null,
            color: done ? Colors.grey : null,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: pastDue
            ? Chip(
                label: const Text('Past due'),
                labelStyle: TextStyle(color: scheme.onError, fontSize: 11),
                backgroundColor: scheme.error,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )
            : (myInv != null && myInv.response == 'pending'
                  ? const Chip(
                      label: Text('Reply'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    )
                  : (done
                        ? Text(item.status == 'closed' ? 'Closed' : 'Done')
                        : null)),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ItemDetailScreen(itemId: item.id),
            ),
          );
          onChanged?.call();
        },
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.color, this.trailing});
  final String text;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color ?? Theme.of(context).colorScheme.primary,
              letterSpacing: 0.8,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

void showError(BuildContext context, Object e) {
  var msg = e.toString();
  final m = RegExp(r'message: ([^,]+)').firstMatch(msg);
  if (m != null) msg = m.group(1)!;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
