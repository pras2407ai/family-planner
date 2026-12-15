import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/repo.dart';
import '../widgets.dart';

class GroceryScreen extends StatefulWidget {
  const GroceryScreen({super.key});
  @override
  State<GroceryScreen> createState() => _GroceryScreenState();
}

class _GroceryScreenState extends State<GroceryScreen> {
  final _input = TextEditingController();
  String? _familyId;
  Stream<List<GroceryItem>>? _stream;

  void _ensureStream() {
    if (_familyId != app.family?.id) {
      _familyId = app.family?.id;
      _stream = Repo.groceries();
    }
  }

  Future<void> _add() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    // "2 x milk", "milk x2" or "milk, eggs, bread" all work.
    for (final part in text.split(RegExp(r'[,\n]'))) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final q =
          RegExp(
            r'^(\d+\s*(?:x|kg|g|l|ml|pcs|pack|packs)?)\s+(.+)$',
            caseSensitive: false,
          ).firstMatch(p) ??
          RegExp(r'^(.+?)\s+x\s*(\d+)$', caseSensitive: false).firstMatch(p);
      String name = p;
      String? qty;
      if (q != null) {
        final a = q.group(1)!, b = q.group(2)!;
        final aIsQty = RegExp(r'^\d').hasMatch(a);
        name = aIsQty ? b : a;
        qty = aIsQty ? a : b;
      }
      try {
        await Repo.addGrocery(name, quantity: qty);
      } catch (e) {
        if (mounted) showError(context, e);
      }
    }
  }

  Future<void> _edit(GroceryItem g) async {
    var cat = g.category;
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.name, style: Theme.of(c).textTheme.titleLarge),
                Text('Added by ${app.nameOf(g.addedBy)}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: groceryCategories
                      .map(
                        (k) => ChoiceChip(
                          label: Text(k),
                          selected: k == cat,
                          onSelected: (_) async {
                            set(() => cat = k);
                            await db
                                .from('grocery_items')
                                .update({'category': k})
                                .eq('id', g.id);
                          },
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () async {
                    await Repo.deleteGrocery(g.id);
                    if (c.mounted) Navigator.pop(c);
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove from list'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureStream();
    if (app.family == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Groceries')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Create or join a family on the Family tab to share a grocery list.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Groceries'),
        actions: [
          IconButton(
            tooltip: 'Clear bought items',
            icon: const Icon(Icons.cleaning_services_outlined),
            onPressed: () => Repo.clearChecked(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _input,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Add items, e.g. "2 milk, eggs, bread"',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: _add,
                ),
              ),
              onSubmitted: (_) => _add(),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<GroceryItem>>(
              stream: _stream,
              builder: (context, snap) {
                if (snap.hasError)
                  return Center(child: Text('Could not load: ${snap.error}'));
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                final all = snap.data!;
                final open = all.where((g) => !g.checked).toList();
                final bought = all.where((g) => g.checked).toList();
                final groups = <String, List<GroceryItem>>{};
                for (final g in open) {
                  groups.putIfAbsent(g.category, () => []).add(g);
                }
                final cats =
                    groceryCategories.where(groups.containsKey).toList()
                      ..addAll(
                        groups.keys.where(
                          (k) => !groceryCategories.contains(k),
                        ),
                      );
                Widget tile(GroceryItem g) => CheckboxListTile(
                  value: g.checked,
                  onChanged: (_) => Repo.toggleGrocery(g),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    g.quantity == null ? g.name : '${g.name}  ·  ${g.quantity}',
                    style: TextStyle(
                      decoration: g.checked ? TextDecoration.lineThrough : null,
                      color: g.checked ? Colors.grey : null,
                    ),
                  ),
                  secondary: GestureDetector(
                    onTap: () => _edit(g),
                    child: PersonAvatar(g.addedBy, radius: 12),
                  ),
                );
                if (all.isEmpty) {
                  return const Center(
                    child: Text(
                      'The list is empty. Add what the family needs.',
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    for (final c in cats) ...[
                      SectionHeader('$c (${groups[c]!.length})'),
                      ...groups[c]!.map(
                        (g) => GestureDetector(
                          onLongPress: () => _edit(g),
                          child: tile(g),
                        ),
                      ),
                    ],
                    if (bought.isNotEmpty) ...[
                      SectionHeader(
                        'In the basket (${bought.length})',
                        color: Colors.grey,
                      ),
                      ...bought.map(tile),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
