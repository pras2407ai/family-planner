import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models.dart';
import 'expense_parser.dart';
import 'statement_parser.dart';

SupabaseClient get db => Supabase.instance.client;

/// Signed-in person, their family and family members. Screens listen to it.
class AppState extends ChangeNotifier {
  Profile? me;
  Family? family;
  Map<String, Profile> members = {};
  List<FamilyInvite> myInvites = [];

  /// Invites my family sent that nobody has answered yet.
  List<FamilyInvite> sentInvites = [];
  bool loading = false;
  RealtimeChannel? _live;
  Timer? _debounce;

  String? get uid => db.auth.currentUser?.id;

  String nameOf(String userId) =>
      userId == uid ? 'You' : (members[userId]?.displayName ?? 'Family member');

  Map<String, String> get nameMap => {
    for (final p in members.values) p.id: p.id == uid ? 'You' : p.displayName,
  };

  List<Profile> get others => members.values.where((p) => p.id != uid).toList();

  Future<void> refresh() async {
    final id = uid;
    if (id == null) return;
    loading = true;
    notifyListeners();
    try {
      final p = await db.from('profiles').select().eq('id', id).maybeSingle();
      me = p == null ? null : Profile.fromMap(p);
      final fm = await db
          .from('family_members')
          .select('family_id')
          .eq('user_id', id)
          .maybeSingle();
      if (fm != null) {
        final f = await db
            .from('families')
            .select()
            .eq('id', fm['family_id'])
            .single();
        family = Family.fromMap(f);
        final rows = await db
            .from('family_members')
            .select('user_id')
            .eq('family_id', family!.id);
        final ids = [for (final r in rows) r['user_id'] as String];
        final profs = ids.isEmpty
            ? <Map<String, dynamic>>[]
            : await db.from('profiles').select().inFilter('id', ids);
        members = {
          for (final p in profs) p['id'] as String: Profile.fromMap(p),
        };
        if (me != null) members.putIfAbsent(me!.id, () => me!);
        final sent = await db
            .from('family_invites')
            .select()
            .eq('family_id', family!.id)
            .eq('status', 'pending')
            .order('created_at');
        sentInvites = sent.map(FamilyInvite.fromMap).toList();
      } else {
        family = null;
        sentInvites = [];
        members = {if (me != null) me!.id: me!};
      }
      final email = db.auth.currentUser?.email?.toLowerCase();
      if (email != null) {
        final inv = await db
            .from('family_invites')
            .select('*, families(name)')
            .eq('status', 'pending')
            .ilike('email', email);
        myInvites = inv.map(FamilyInvite.fromMap).toList();
      }
    } finally {
      loading = false;
      notifyListeners();
    }
    _listen();
  }

  /// Refresh by itself when someone joins, leaves, or an invite changes.
  void _listen() {
    if (_live != null) return;
    void later(_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 600), refresh);
    }

    _live = db
        .channel('family-live')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_members',
          callback: later,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_invites',
          callback: later,
        )
        .subscribe();
  }

  void clear() {
    if (_live != null) db.removeChannel(_live!);
    _live = null;
    _debounce?.cancel();
    sentInvites = [];
    me = null;
    family = null;
    members = {};
    myInvites = [];
    notifyListeners();
  }
}

final app = AppState();

String _iso(DateTime? d) => d!.toUtc().toIso8601String();

class Repo {
  // ------------------------------------------------------------ family
  static Future<void> createFamily(String name) async {
    await db.rpc('create_family', params: {'p_name': name});
    await app.refresh();
  }

  static Future<void> joinByCode(String code) async {
    await db.rpc('join_family_by_code', params: {'p_code': code});
    await app.refresh();
  }

  static Future<void> respondInvite(String id, bool accept) async {
    await db.rpc(
      'respond_family_invite',
      params: {'p_invite': id, 'p_accept': accept},
    );
    await app.refresh();
  }

  static Future<void> leaveFamily() async {
    await db.rpc('leave_family');
    await app.refresh();
  }

  /// Saves the invite and emails it (server side, through Brevo).
  static Future<void> inviteByEmail(String email) async {
    try {
      await db.functions.invoke('send-invite', body: {'email': email.trim()});
    } on FunctionException catch (e) {
      final d = e.details;
      throw Exception(
        d is Map && d['error'] != null
            ? d['error']
            : 'Could not send the invite.',
      );
    } finally {
      await app.refresh();
    }
  }

  static Future<void> cancelInvite(String id) async {
    await db.from('family_invites').delete().eq('id', id);
    await app.refresh();
  }

  static Future<void> updateName(String name) async {
    await db.from('profiles').update({'display_name': name}).eq('id', app.uid!);
    await app.refresh();
  }

  // ------------------------------------------------------------ items
  static const _itemSelect = '*, item_invitees(*)';

  static Future<List<PlanItem>> items({DateTime? from, DateTime? to}) async {
    var q = db.from('items').select(_itemSelect);
    final rows = await q.order('created_at', ascending: false).limit(1000);
    var list = rows.map(PlanItem.fromMap).toList();
    if (from != null && to != null) {
      list = list.where((i) {
        final w = i.when;
        return w != null && !w.isBefore(from) && w.isBefore(to);
      }).toList();
    }
    return list;
  }

  static Future<PlanItem?> item(String id) async {
    final r = await db
        .from('items')
        .select(_itemSelect)
        .eq('id', id)
        .maybeSingle();
    return r == null ? null : PlanItem.fromMap(r);
  }

  /// Live updates for items and responses; emits whenever anything changes.
  static Stream<void> itemChanges() {
    final a = db.from('items').stream(primaryKey: ['id']).map((_) {});
    final b = db
        .from('item_invitees')
        .stream(primaryKey: ['item_id', 'user_id'])
        .map((_) {});
    final c = StreamController<void>.broadcast();
    final subs = [
      a.listen(c.add, onError: (_) {}),
      b.listen(c.add, onError: (_) {}),
    ];
    c.onCancel = () {
      for (final s in subs) {
        s.cancel();
      }
    };
    return c.stream;
  }

  static Future<String> saveItem({
    String? id,
    required ItemKind kind,
    required String title,
    String? notes,
    String? location,
    DateTime? startsAt,
    DateTime? endsAt,
    DateTime? dueAt,
    bool allDay = false,
    bool isPrivate = false,
    required Set<String> invitees,
  }) async {
    final data = {
      'kind': kind.name,
      'title': title,
      'notes': notes,
      'location': location,
      'starts_at': startsAt == null ? null : _iso(startsAt),
      'ends_at': endsAt == null ? null : _iso(endsAt),
      'due_at': dueAt == null ? null : _iso(dueAt),
      'all_day': allDay,
      'is_private': isPrivate,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    String itemId;
    if (id == null) {
      final r = await db.from('items').insert(data).select('id').single();
      itemId = r['id'] as String;
    } else {
      await db.from('items').update(data).eq('id', id);
      itemId = id;
    }
    final existing = await db
        .from('item_invitees')
        .select('user_id')
        .eq('item_id', itemId);
    final have = existing.map((e) => e['user_id'] as String).toSet();
    final toAdd = invitees.difference(have);
    final toRemove = have.difference(invitees);
    if (toAdd.isNotEmpty) {
      await db.from('item_invitees').insert([
        for (final u in toAdd) {'item_id': itemId, 'user_id': u},
      ]);
    }
    for (final u in toRemove) {
      await db
          .from('item_invitees')
          .delete()
          .eq('item_id', itemId)
          .eq('user_id', u);
    }
    // A changed time means everyone should look again.
    if (id != null) {
      await db
          .from('item_invitees')
          .update({
            'response': 'pending',
            'proposed_start': null,
            'proposed_end': null,
          })
          .eq('item_id', itemId)
          .eq('response', 'proposed');
    }
    return itemId;
  }

  static Future<void> setStatus(String id, String status) => db
      .from('items')
      .update({
        'status': status,
        'completed_at': status == 'open'
            ? null
            : DateTime.now().toUtc().toIso8601String(),
        'completed_by': status == 'open' ? null : app.uid,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', id);

  static Future<void> deleteItem(String id) =>
      db.from('items').delete().eq('id', id);

  static Future<void> respond(
    String itemId,
    String response, {
    DateTime? proposedStart,
    DateTime? proposedEnd,
    String? note,
  }) {
    return db
        .from('item_invitees')
        .update({
          'response': response,
          'proposed_start': proposedStart == null ? null : _iso(proposedStart),
          'proposed_end': proposedEnd == null ? null : _iso(proposedEnd),
          'note': note,
          'responded_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('item_id', itemId)
        .eq('user_id', app.uid!);
  }

  /// Owner takes a proposed time: move the item and mark that person accepted.
  static Future<void> acceptProposal(PlanItem item, Invitee inv) async {
    final isAppt = item.kind == ItemKind.appointment;
    await db
        .from('items')
        .update({
          if (isAppt) 'starts_at': _iso(inv.proposedStart),
          if (isAppt)
            'ends_at': inv.proposedEnd == null ? null : _iso(inv.proposedEnd),
          if (!isAppt) 'due_at': _iso(inv.proposedStart),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', item.id);
    await db
        .from('item_invitees')
        .update({'response': 'pending'})
        .eq('item_id', item.id)
        .neq('user_id', inv.userId);
    await db
        .from('item_invitees')
        .update({
          'response': 'accepted',
          'proposed_start': null,
          'proposed_end': null,
        })
        .eq('item_id', item.id)
        .eq('user_id', inv.userId);
  }

  // ------------------------------------------------------------ calendar
  static Future<List<CalendarEventRow>> familyEvents(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await db
        .from('calendar_events')
        .select()
        .lt('starts_at', _iso(to))
        .gt('ends_at', _iso(from))
        .order('starts_at');
    return rows.map(CalendarEventRow.fromMap).toList();
  }

  // ------------------------------------------------------------ groceries
  static Stream<List<GroceryItem>> groceries() {
    final fid = app.family?.id;
    if (fid == null) return Stream.value(const []);
    return db
        .from('grocery_items')
        .stream(primaryKey: ['id'])
        .eq('family_id', fid)
        .order('created_at')
        .map((rows) => rows.map(GroceryItem.fromMap).toList());
  }

  static Future<void> addGrocery(
    String name, {
    String? quantity,
    String? category,
  }) => db.from('grocery_items').insert({
    'family_id': app.family!.id,
    'name': name,
    'quantity': quantity,
    'category': category ?? guessGroceryCategory(name),
  });

  static Future<void> setGroceryChecked(String id, bool checked) => db
      .from('grocery_items')
      .update({'checked': checked, 'checked_by': checked ? app.uid : null})
      .eq('id', id);

  static Future<void> updateGrocery(
    String id, {
    required String name,
    String? quantity,
    required String category,
  }) => db
      .from('grocery_items')
      .update({'name': name, 'quantity': quantity, 'category': category})
      .eq('id', id);

  static Future<void> deleteGrocery(String id) =>
      db.from('grocery_items').delete().eq('id', id);

  static Future<void> clearChecked() => db
      .from('grocery_items')
      .delete()
      .eq('family_id', app.family!.id)
      .eq('checked', true);

  // ------------------------------------------------------------ expenses
  static Future<List<Expense>> expenses(DateTime from, DateTime to) async {
    final rows = await db
        .from('expenses')
        .select()
        .gte('occurred_at', _iso(from))
        .lt('occurred_at', _iso(to))
        .order('occurred_at', ascending: false)
        .limit(5000);
    return rows.map(Expense.fromMap).toList();
  }

  static Future<int> importParsed(
    List<ParsedExpense> list,
    String source,
  ) async {
    if (list.isEmpty) return 0;
    final rows = [
      for (final p in list)
        {
          'amount': p.amount,
          'currency': p.currency,
          'merchant': p.merchant,
          'category': p.category,
          'occurred_at': _iso(p.occurredAt),
          'source': source,
          'source_hash': p.hash,
          'raw_text': p.rawText,
        },
    ];
    final inserted = await db
        .from('expenses')
        .upsert(rows, onConflict: 'user_id,source_hash', ignoreDuplicates: true)
        .select('id');
    return inserted.length;
  }

  /// Sends a statement PDF to the server, which returns its text lines.
  static Future<StatementResult> readStatementPdf(Uint8List bytes) async {
    try {
      final r = await db.functions.invoke(
        'parse-statement',
        body: {'pdf': base64Encode(bytes)},
      );
      final lines = (r.data as Map)['lines'] as List;
      return StatementParser.parsePdfLines(lines);
    } on FunctionException catch (e) {
      final d = e.details;
      throw Exception(
        d is Map && d['error'] != null ? d['error'] : 'Could not read the PDF.',
      );
    }
  }

  /// Saves the chosen statement rows. Rows already imported are skipped.
  static Future<int> importStatement(List<StatementRow> rows) async {
    if (rows.isEmpty) return 0;
    var added = 0;
    for (var i = 0; i < rows.length; i += 200) {
      final chunk = rows.skip(i).take(200);
      final inserted = await db
          .from('expenses')
          .upsert(
            [
              for (final r in chunk)
                {
                  'amount': r.amount,
                  'currency': r.currency,
                  'merchant': r.merchant,
                  'category': r.category,
                  'occurred_at': _iso(r.date),
                  'source': 'manual',
                  'source_hash': r.hash,
                  'raw_text': 'Bank statement: ${r.description}',
                },
            ],
            onConflict: 'user_id,source_hash',
            ignoreDuplicates: true,
          )
          .select('id');
      added += inserted.length;
    }
    return added;
  }

  static Future<void> saveExpense({
    String? id,
    required double amount,
    required String currency,
    required String merchant,
    required String category,
    required DateTime occurredAt,
  }) async {
    final data = {
      'amount': amount,
      'currency': currency,
      'merchant': merchant,
      'category': category,
      'occurred_at': _iso(occurredAt),
    };
    if (id == null) {
      await db.from('expenses').insert({...data, 'source': 'manual'});
    } else {
      await db.from('expenses').update(data).eq('id', id);
    }
  }

  static Future<void> deleteExpense(String id) =>
      db.from('expenses').delete().eq('id', id);

  // ------------------------------------------------------------ links
  static Future<MyLinks> myLinks() async {
    final r = await db.rpc('my_links');
    return MyLinks.fromMap(Map<String, dynamic>.from(r as Map));
  }

  static Future<MyLinks> resetLinks() async {
    final r = await db.rpc('reset_my_links');
    return MyLinks.fromMap(Map<String, dynamic>.from(r as Map));
  }

  static Future<List<Map<String, dynamic>>> subscriptions() async =>
      List<Map<String, dynamic>>.from(
        await db.from('calendar_subscriptions').select().order('created_at'),
      );

  static Future<void> addSubscription(String name, String url) async {
    await db.from('calendar_subscriptions').insert({
      'name': name,
      'url': url.trim(),
    });
    await importSubscriptions();
  }

  static Future<void> removeSubscription(String id) async {
    await db
        .from('calendar_events')
        .delete()
        .eq('user_id', app.uid!)
        .like('source_id', 'sub:$id:%');
    await db.from('calendar_subscriptions').delete().eq('id', id);
  }

  /// Asks the server to re-read this person's shared calendar links now.
  static Future<void> importSubscriptions() async {
    try {
      await db.functions.invoke('calendar-import', body: const {});
    } catch (_) {
      // The server also refreshes every 30 minutes.
    }
  }
}

class MyLinks {
  MyLinks(this.feedToken, this.ingestToken);
  final String feedToken;
  final String ingestToken;
  factory MyLinks.fromMap(Map<String, dynamic> m) =>
      MyLinks(m['feed_token'] as String, m['ingest_token'] as String);

  static String get _host => Uri.parse(Config.supabaseUrl).host;
  String get feedHttps =>
      'https://$_host/functions/v1/calendar-feed?key=$feedToken';
  String get feedWebcal =>
      'webcal://$_host/functions/v1/calendar-feed?key=$feedToken';
  String get ingestUrl =>
      'https://$_host/functions/v1/ingest-expense?key=$ingestToken';
}

const groceryCategories = [
  'Produce',
  'Dairy & Eggs',
  'Bakery',
  'Meat & Fish',
  'Pantry',
  'Frozen',
  'Drinks',
  'Snacks',
  'Household',
  'Baby & Kids',
  'Personal care',
  'Other',
];

String guessGroceryCategory(String name) {
  final n = name.toLowerCase();
  bool has(List<String> ks) => ks.any(n.contains);
  if (has([
    'apple',
    'banana',
    'tomato',
    'onion',
    'potato',
    'lettuce',
    'spinach',
    'fruit',
    'veg',
    'carrot',
    'cucumber',
    'pepper',
    'lemon',
    'lime',
    'garlic',
    'ginger',
    'berries',
    'grape',
    'orange',
    'mango',
    'avocado',
    'coriander',
    'chilli',
  ])) {
    return 'Produce';
  }
  if (has([
    'milk',
    'cheese',
    'yogurt',
    'yoghurt',
    'butter',
    'egg',
    'cream',
    'paneer',
    'curd',
    'kwark',
    'ghee',
  ])) {
    return 'Dairy & Eggs';
  }
  if (has([
    'bread',
    'bun',
    'croissant',
    'bagel',
    'roti',
    'naan',
    'tortilla',
    'cake',
  ])) {
    return 'Bakery';
  }
  if (has([
    'chicken',
    'beef',
    'pork',
    'fish',
    'salmon',
    'mince',
    'lamb',
    'prawn',
    'shrimp',
    'tuna',
    'mutton',
  ])) {
    return 'Meat & Fish';
  }
  if (has([
    'rice',
    'pasta',
    'flour',
    'oil',
    'sugar',
    'salt',
    'dal',
    'lentil',
    'bean',
    'spice',
    'sauce',
    'atta',
    'cereal',
    'oats',
    'honey',
    'jam',
    'tea',
    'coffee',
  ])) {
    return 'Pantry';
  }
  if (has(['frozen', 'ice cream', 'peas'])) return 'Frozen';
  if (has(['water', 'juice', 'soda', 'cola', 'beer', 'wine'])) return 'Drinks';
  if (has([
    'chips',
    'crisps',
    'chocolate',
    'biscuit',
    'cookie',
    'nuts',
    'snack',
  ])) {
    return 'Snacks';
  }
  if (has([
    'soap',
    'detergent',
    'tissue',
    'toilet',
    'paper',
    'bin bag',
    'dish',
    'cleaner',
    'sponge',
    'foil',
  ])) {
    return 'Household';
  }
  if (has(['diaper', 'nappy', 'luier', 'wipes', 'formula', 'baby']))
    return 'Baby & Kids';
  if (has([
    'shampoo',
    'toothpaste',
    'toothbrush',
    'deodorant',
    'razor',
    'lotion',
  ])) {
    return 'Personal care';
  }
  return 'Other';
}
