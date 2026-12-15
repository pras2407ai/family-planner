import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/insights.dart';
import '../services/repo.dart';
import '../services/statement_parser.dart';
import '../widgets.dart';
import 'expenses_screen.dart' show expenseCategories;

/// Lets the person pick a bank statement (CSV or PDF), then opens the
/// preview. Returns how many expenses were added, or null if cancelled.
Future<int?> pickAndImportStatement(BuildContext context) async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'tab', 'txt', 'pdf'],
  );
  final file = picked.firstOrNull;
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return null;

  final StatementResult result;
  try {
    if (file.name.toLowerCase().endsWith('.pdf')) {
      toast(context, 'Reading the PDF…');
      result = await Repo.readStatementPdf(bytes);
    } else {
      result = StatementParser.parseCsv(_decode(bytes));
    }
  } catch (e) {
    if (context.mounted) showError(context, e);
    return null;
  }
  if (!context.mounted) return null;
  if (result.rows.isEmpty) {
    toast(
      context,
      'No transactions found in ${file.name}. Try the CSV download from your bank.',
    );
    return null;
  }
  return Navigator.of(context).push<int>(
    MaterialPageRoute(
      builder: (_) =>
          StatementImportScreen(result: result, fileName: file.name),
    ),
  );
}

String _decode(Uint8List bytes) {
  try {
    return const Utf8Decoder().convert(bytes);
  } catch (_) {
    return const Latin1Decoder().convert(bytes); // older bank exports
  }
}

class StatementImportScreen extends StatefulWidget {
  const StatementImportScreen({
    super.key,
    required this.result,
    required this.fileName,
  });
  final StatementResult result;
  final String fileName;

  @override
  State<StatementImportScreen> createState() => _StatementImportScreenState();
}

class _StatementImportScreenState extends State<StatementImportScreen> {
  late final List<StatementRow> _rows;
  final Set<StatementRow> _chosen = {};
  final Set<StatementRow> _maybeLogged = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _rows = widget.result.debits..sort((a, b) => b.date.compareTo(a.date));
    _chosen.addAll(_rows.where((r) => !r.looksLikeOwnTransfer));
    _checkAlreadyLogged();
  }

  /// Unticks payments that look already logged (same amount within a day),
  /// e.g. picked up earlier from a bank notification.
  Future<void> _checkAlreadyLogged() async {
    if (_rows.isEmpty) return;
    final from = _rows.last.date.subtract(const Duration(days: 2));
    final to = _rows.first.date.add(const Duration(days: 2));
    final List<Expense> existing;
    try {
      existing = await Repo.expenses(from, to);
    } catch (_) {
      return;
    }
    final mine = existing.where((e) => e.userId == app.uid).toList();
    for (final r in _rows) {
      final hit = mine.any(
        (e) =>
            (e.amount - r.amount).abs() < 0.01 &&
            e.occurredAt.difference(r.date).inHours.abs() <= 36,
      );
      if (hit) _maybeLogged.add(r);
    }
    if (mounted) setState(() => _chosen.removeAll(_maybeLogged));
  }

  Future<void> _import() async {
    setState(() => _saving = true);
    try {
      final n = await Repo.importStatement(
        _rows.where(_chosen.contains).toList(),
      );
      if (mounted) Navigator.pop(context, n);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickCategory(StatementRow r) async {
    final c = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        title: Text(r.merchant),
        children: [
          for (final c in expenseCategories)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, c),
              child: Text(c),
            ),
        ],
      ),
    );
    if (c != null) setState(() => r.category = c);
  }

  @override
  Widget build(BuildContext context) {
    final credits = widget.result.rows.length - _rows.length;
    final total = _rows
        .where(_chosen.contains)
        .fold<double>(0, (a, r) => a + r.amount);
    final cur = _rows.isEmpty ? 'EUR' : _rows.first.currency;
    final allOn = _chosen.length == _rows.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import statement'),
        actions: [
          TextButton(
            onPressed: () =>
                setState(() => allOn ? _chosen.clear() : _chosen.addAll(_rows)),
            child: Text(allOn ? 'None' : 'All'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '${widget.fileName} · ${widget.result.format}\n'
              '${_rows.length} payments found'
              '${credits > 0 ? ', $credits incoming payments left out' : ''}. '
              'Transfers to savings and payments that look already logged '
              'are unticked. Tap a category to change it.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final r in _rows)
            CheckboxListTile(
              value: _chosen.contains(r),
              onChanged: (v) => setState(
                () => v == true ? _chosen.add(r) : _chosen.remove(r),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                r.merchant,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(DateFormat.MMMd().format(r.date)),
                  ActionChip(
                    label: Text(r.category),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _pickCategory(r),
                  ),
                  if (_maybeLogged.contains(r))
                    const Text('Already logged?')
                  else if (r.looksLikeOwnTransfer)
                    const Text('Own transfer?'),
                ],
              ),
              secondary: Text(money(r.amount, r.currency)),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving || _chosen.isEmpty ? null : _import,
        icon: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.download_done),
        label: Text('Add ${_chosen.length} · ${money(total, cur)}'),
      ),
    );
  }
}
