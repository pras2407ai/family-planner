DateTime? _dt(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();

class Profile {
  Profile({required this.id, required this.displayName, required this.email});
  final String id;
  final String displayName;
  final String email;

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: m['id'] as String,
        displayName: (m['display_name'] as String?)?.trim().isNotEmpty == true
            ? m['display_name'] as String
            : (m['email'] as String? ?? 'Someone'),
        email: m['email'] as String? ?? '',
      );

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
    return displayName.isEmpty ? '?' : displayName[0].toUpperCase();
  }
}

class Family {
  Family({required this.id, required this.name, required this.inviteCode});
  final String id;
  final String name;
  final String inviteCode;

  factory Family.fromMap(Map<String, dynamic> m) => Family(
        id: m['id'] as String,
        name: m['name'] as String,
        inviteCode: m['invite_code'] as String? ?? '',
      );
}

class FamilyInvite {
  FamilyInvite({
    required this.id,
    required this.familyId,
    required this.email,
    required this.status,
    this.familyName,
  });
  final String id;
  final String familyId;
  final String email;
  final String status;
  final String? familyName;

  factory FamilyInvite.fromMap(Map<String, dynamic> m) => FamilyInvite(
        id: m['id'] as String,
        familyId: m['family_id'] as String,
        email: m['email'] as String,
        status: m['status'] as String,
        familyName: (m['families'] as Map<String, dynamic>?)?['name'] as String?,
      );
}

enum ItemKind { appointment, reminder, todo }

extension ItemKindX on ItemKind {
  String get label => switch (this) {
        ItemKind.appointment => 'Appointment',
        ItemKind.reminder => 'Reminder',
        ItemKind.todo => 'To-do',
      };
}

class Invitee {
  Invitee({
    required this.userId,
    required this.response,
    this.proposedStart,
    this.proposedEnd,
    this.note,
  });
  final String userId;
  final String response; // pending | accepted | declined | proposed
  final DateTime? proposedStart;
  final DateTime? proposedEnd;
  final String? note;

  factory Invitee.fromMap(Map<String, dynamic> m) => Invitee(
        userId: m['user_id'] as String,
        response: m['response'] as String,
        proposedStart: _dt(m['proposed_start']),
        proposedEnd: _dt(m['proposed_end']),
        note: m['note'] as String?,
      );
}

class PlanItem {
  PlanItem({
    required this.id,
    required this.ownerId,
    required this.kind,
    required this.title,
    this.notes,
    this.location,
    this.startsAt,
    this.endsAt,
    this.dueAt,
    this.allDay = false,
    this.isPrivate = false,
    this.status = 'open',
    this.completedAt,
    this.invitees = const [],
  });

  final String id;
  final String ownerId;
  final ItemKind kind;
  final String title;
  final String? notes;
  final String? location;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? dueAt;
  final bool allDay;
  final bool isPrivate;
  final String status; // open | completed | closed
  final DateTime? completedAt;
  final List<Invitee> invitees;

  factory PlanItem.fromMap(Map<String, dynamic> m) => PlanItem(
        id: m['id'] as String,
        ownerId: m['owner_id'] as String,
        kind: ItemKind.values.byName(m['kind'] as String),
        title: m['title'] as String,
        notes: m['notes'] as String?,
        location: m['location'] as String?,
        startsAt: _dt(m['starts_at']),
        endsAt: _dt(m['ends_at']),
        dueAt: _dt(m['due_at']),
        allDay: m['all_day'] as bool? ?? false,
        isPrivate: m['is_private'] as bool? ?? false,
        status: m['status'] as String? ?? 'open',
        completedAt: _dt(m['completed_at']),
        invitees: ((m['item_invitees'] as List?) ?? const [])
            .map((e) => Invitee.fromMap(e as Map<String, dynamic>))
            .toList(),
      );

  bool get isOpen => status == 'open';

  /// The moment this item is considered over: end of an appointment,
  /// or the due time of a reminder / to-do.
  DateTime? get deadline => switch (kind) {
        ItemKind.appointment => endsAt ?? startsAt,
        _ => dueAt ?? startsAt,
      };

  /// When it shows on the calendar.
  DateTime? get when => startsAt ?? dueAt;

  /// Requirement 6: open items whose time has passed stay "past due"
  /// until someone completes or closes them.
  bool isPastDue([DateTime? now]) {
    final d = deadline;
    if (!isOpen || d == null) return false;
    final ref = now ?? DateTime.now();
    if (allDay) {
      final endOfDay = DateTime(d.year, d.month, d.day).add(const Duration(days: 1));
      return ref.isAfter(endOfDay);
    }
    return ref.isAfter(d);
  }

  Invitee? inviteeFor(String userId) {
    for (final i in invitees) {
      if (i.userId == userId) return i;
    }
    return null;
  }
}

class CalendarEventRow {
  CalendarEventRow({
    required this.userId,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.allDay,
    this.location,
    this.calendarName = '',
  });
  final String userId;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool allDay;
  final String? location;
  final String calendarName;

  factory CalendarEventRow.fromMap(Map<String, dynamic> m) => CalendarEventRow(
        userId: m['user_id'] as String,
        title: m['title'] as String? ?? '',
        startsAt: _dt(m['starts_at'])!,
        endsAt: _dt(m['ends_at'])!,
        allDay: m['all_day'] as bool? ?? false,
        location: m['location'] as String?,
        calendarName: m['calendar_name'] as String? ?? '',
      );
}

class GroceryItem {
  GroceryItem({
    required this.id,
    required this.name,
    this.quantity,
    required this.category,
    required this.checked,
    required this.addedBy,
    required this.createdAt,
  });
  final String id;
  final String name;
  final String? quantity;
  final String category;
  final bool checked;
  final String addedBy;
  final DateTime createdAt;

  factory GroceryItem.fromMap(Map<String, dynamic> m) => GroceryItem(
        id: m['id'] as String,
        name: m['name'] as String,
        quantity: m['quantity'] as String?,
        category: m['category'] as String? ?? 'Other',
        checked: m['checked'] as bool? ?? false,
        addedBy: m['added_by'] as String,
        createdAt: _dt(m['created_at'])!,
      );
}

class Expense {
  Expense({
    required this.id,
    required this.userId,
    required this.amount,
    required this.currency,
    required this.merchant,
    required this.category,
    required this.occurredAt,
    required this.source,
    this.rawText,
  });
  final String id;
  final String userId;
  final double amount;
  final String currency;
  final String merchant;
  final String category;
  final DateTime occurredAt;
  final String source;
  final String? rawText;

  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
        id: m['id'] as String,
        userId: m['user_id'] as String,
        amount: (m['amount'] as num).toDouble(),
        currency: m['currency'] as String? ?? 'EUR',
        merchant: m['merchant'] as String? ?? '',
        category: m['category'] as String? ?? 'Other',
        occurredAt: _dt(m['occurred_at'])!,
        source: m['source'] as String? ?? 'manual',
        rawText: m['raw_text'] as String?,
      );
}
