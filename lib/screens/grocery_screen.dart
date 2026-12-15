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

  /// Shown at once on tap, before the server confirms.
  final Map<String, bool> _checkedNow = {};
  final Set<String> _removedNow = {};

  bool _isChecked(GroceryItem g) => _checkedNow[g.id] ?? g.checked;

  Future<void> _toggle(GroceryItem g) async {
    final now = !_isChecked(g);
    setState(() => _checkedNow[g.id] = now);
    try {
      await Repo.setGroceryChecked(g.id, now);
    } catch (e) {
      if (mounted) {
        setState(() => _checkedNow.remove(g.id));
        showError(context, e);
      }
    }
  }

  Future<void> _remove(GroceryItem g) async {
    setState(() => _removedNow.add(g.id));
    try {
      await Repo.deleteGrocery(g.id);
    } catch (e) {
      if (mounted) {
        setState(() => _removedNow.remove(g.id));
        showError(context, e);
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Removed ${g.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => Repo.addGrocery(
            g.name,
            quantity: g.quantity,
            category: g.category,
          ),
        ),
      ),
    );
  }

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
    final name = TextEditingController(text: g.name);
    final qty = TextEditingController(text: g.quantity ?? '');
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.of(c).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Edit item', style: Theme.of(c).textTheme.titleLarge),
                Text('Added by ${app.nameOf(g.addedBy)}'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: name,
                        autofocus: true,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(labelText: 'Item'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: qty,
                        decoration: const InputDecoration(labelText: 'Qty'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: groceryCategories
                      .map(
                        (k) => ChoiceChip(
                          label: Text(k),
                          selected: k == cat,
                          onSelected: (_) => set(() => cat = k),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(c, false);
                        _remove(g);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (save != true || name.text.trim().isEmpty) return;
    try {
      await Repo.updateGrocery(
        g.id,
        name: name.text.trim(),
        quantity: qty.text.trim().isEmpty ? null : qty.text.trim(),
        category: cat,
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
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
            tooltip: 'Remove ticked items',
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
                final all = snap.data!
                    .where((g) => !_removedNow.contains(g.id))
                    .toList();
                // Forget local taps once the server agrees.
                for (final g in snap.data!) {
                  if (_checkedNow[g.id] == g.checked) _checkedNow.remove(g.id);
                }
                final groups = <String, List<GroceryItem>>{};
                for (final g in all) {
                  groups.putIfAbsent(g.category, () => []).add(g);
                }
                // Ticked items stay in place, struck through, below the rest.
                for (final l in groups.values) {
                  l.sort((a, b) {
                    final c = (_isChecked(a) ? 1 : 0) - (_isChecked(b) ? 1 : 0);
                    return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
                  });
                }
                final cats =
                    groceryCategories.where(groups.containsKey).toList()
                      ..addAll(
                        groups.keys.where(
                          (k) => !groceryCategories.contains(k),
                        ),
                      );
                Widget tile(GroceryItem g) {
                  final done = _isChecked(g);
                  return CheckboxListTile(
                    value: done,
                    onChanged: (_) => _toggle(g),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: const EdgeInsets.only(left: 8),
                    title: Text(
                      g.quantity == null
                          ? g.name
                          : '${g.name}  ·  ${g.quantity}',
                      style: TextStyle(
                        decoration: done ? TextDecoration.lineThrough : null,
                        color: done ? Colors.grey : null,
                      ),
                    ),
                    secondary: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PersonAvatar(g.addedBy, radius: 11),
                        IconButton(
                          tooltip: 'Edit',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _edit(g),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () => _remove(g),
                        ),
                      ],
                    ),
                  );
                }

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
                      SectionHeader(
                        '$c (${groups[c]!.where((g) => !_isChecked(g)).length})',
                      ),
                      ...groups[c]!.map(tile),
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
