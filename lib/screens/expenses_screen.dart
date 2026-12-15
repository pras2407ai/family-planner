import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/expense_parser.dart';
import '../services/insights.dart';
import '../services/message_scanner.dart';
import '../services/repo.dart';
import '../widgets.dart';
import 'dashboard_screen.dart';
import 'links_screen.dart';
import 'statement_import_screen.dart';

final expenseCategories = [...ExpenseParser.categoryKeywords.keys, 'Other'];

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  DateTime _month = monthStart(DateTime.now());
  List<Expense> _list = [];
  bool _loading = true;
  bool _scanning = false;
  bool _sms = false;
  bool _notif = false;

  @override
  void initState() {
    super.initState();
    _load();
    _status();
  }

  Future<void> _status() async {
    if (kIsWeb) return;
    final s = await MessageScanner.smsEnabled();
    final n = await MessageScanner.notificationAccess();
    if (mounted) {
      setState(() {
        _sms = s;
        _notif = n;
      });
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final l = await Repo.expenses(_month, nextMonth(_month));
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final r = await MessageScanner.scanAll();
      if (mounted) {
        toast(
          context,
          r.found == 0
              ? 'No new spending messages found.'
              : 'Found ${r.found} spending messages, ${r.added} new.',
        );
      }
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _settings() async {
    if (kIsWeb) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const IphoneShortcutScreen()));
      _load();
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Track spending from messages',
                    style: Theme.of(c).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Messages are read on this phone only. Just the amount, shop, date and '
                    'the payment line are saved, and personal chats are skipped.',
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bank and card SMS'),
                    subtitle: const Text('Looks back 90 days the first time'),
                    value: _sms,
                    onChanged: (v) async {
                      if (v) {
                        final ok = await MessageScanner.enableSms();
                        if (!ok && c.mounted)
                          toast(c, 'SMS permission was not granted.');
                      } else {
                        await MessageScanner.disableSms();
                      }
                      await _status();
                      set(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Banking app notifications'),
                    subtitle: const Text(
                      'For banks that notify instead of texting. Opens Android '
                      'settings: allow "Family Planner".',
                    ),
                    value: _notif,
                    onChanged: (_) async {
                      await MessageScanner.openNotificationAccessSettings();
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () async {
                        await _status();
                        set(() {});
                      },
                      child: const Text('Refresh status'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    await _status();
  }

  Future<void> _editExpense([Expense? e]) async {
    final amount = TextEditingController(
      text: e?.amount.toStringAsFixed(2) ?? '',
    );
    final merchant = TextEditingController(text: e?.merchant ?? '');
    var cat = e?.category ?? 'Other';
    var cur = e?.currency ?? (_list.isNotEmpty ? _list.first.currency : 'EUR');
    var when = e?.occurredAt ?? DateTime.now();
    final mine = e == null || e.userId == app.uid;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(c).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: amount,
                      enabled: mine,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: cur,
                    items: {'EUR', 'INR', 'USD', 'GBP', cur}
                        .map((x) => DropdownMenuItem(value: x, child: Text(x)))
                        .toList(),
                    onChanged: mine ? (v) => set(() => cur = v!) : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: merchant,
                enabled: mine,
                decoration: const InputDecoration(
                  labelText: 'Where / what',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(fmtDay(when)),
                leading: const Icon(Icons.event),
                onTap: !mine
                    ? null
                    : () async {
                        final d = await showDatePicker(
                          context: c,
                          initialDate: when,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (d != null)
                          set(
                            () => when = DateTime(d.year, d.month, d.day, 12),
                          );
                      },
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: expenseCategories
                    .map(
                      (k) => ChoiceChip(
                        label: Text(k),
                        selected: k == cat,
                        onSelected: mine ? (_) => set(() => cat = k) : null,
                      ),
                    )
                    .toList(),
              ),
              if (e?.rawText != null) ...[
                const SizedBox(height: 8),
                Text(e!.rawText!, style: Theme.of(c).textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
              if (mine)
                Row(
                  children: [
                    if (e != null)
                      TextButton(
                        onPressed: () async {
                          await Repo.deleteExpense(e.id);
                          if (c.mounted) Navigator.pop(c);
                        },
                        child: const Text('Delete'),
                      ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () async {
                        final a = ExpenseParser.parseAmount(amount.text);
                        if (a == null || a <= 0) {
                          toast(c, 'Enter an amount.');
                          return;
                        }
                        await Repo.saveExpense(
                          id: e?.id,
                          amount: a,
                          currency: cur,
                          merchant: merchant.text.trim(),
                          category: cat,
                          occurredAt: when,
                        );
                        if (c.mounted) Navigator.pop(c);
                      },
                      child: const Text('Save'),
                    ),
                  ],
                )
              else
                Text('Added by ${app.nameOf(e.userId)}'),
            ],
          ),
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final total = <String, double>{};
    for (final e in _list) {
      total[e.currency] = (total[e.currency] ?? 0) + e.amount;
    }
    final scanOff = !_sms && !_notif;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          IconButton(
            tooltip: 'Upload bank statement (CSV or PDF)',
            icon: const Icon(Icons.upload_file),
            onPressed: () async {
              final n = await pickAndImportStatement(context);
              if (n == null || !mounted) return;
              toast(
                context,
                n == 0
                    ? 'Nothing new: those payments were already added.'
                    : 'Added $n expenses from the statement.',
              );
              _load();
            },
          ),
          IconButton(
            tooltip: 'Message tracking settings',
            icon: const Icon(Icons.tune),
            onPressed: _settings,
          ),
          if (!kIsWeb)
            IconButton(
              tooltip: 'Scan messages now',
              icon: _scanning
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.mark_email_read_outlined),
              onPressed: _scanning ? null : _scan,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editExpense(),
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () {
                    _month = prevMonth(_month);
                    _load();
                  },
                ),
                Expanded(
                  child: Text(
                    DateFormat.yMMMM().format(_month),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () {
                    _month = nextMonth(_month);
                    _load();
                  },
                ),
              ],
            ),
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              child: ListTile(
                title: Text(
                  total.isEmpty
                      ? 'Nothing spent yet'
                      : total.entries
                            .map((e) => money(e.value, e.key))
                            .join(' + '),
                ),
                subtitle: Text(
                  '${_list.length} expenses this month · family total',
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DashboardScreen(month: _month),
                    ),
                  ),
                  child: const Text('Dashboard'),
                ),
              ),
            ),
            if (scanOff)
              Card(
                margin: const EdgeInsets.all(12),
                child: ListTile(
                  leading: const Icon(Icons.sms_outlined),
                  title: const Text('Track spending automatically'),
                  subtitle: Text(
                    kIsWeb
                        ? 'On iPhone, a Shortcuts automation can forward bank texts here.'
                        : 'Let the app read bank SMS or banking app notifications.',
                  ),
                  onTap: _settings,
                ),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            ..._list.map(
              (e) => ListTile(
                leading: PersonAvatar(e.userId),
                title: Text(e.merchant.isEmpty ? e.category : e.merchant),
                subtitle: Text(
                  '${e.category} · ${fmtDay(e.occurredAt)}'
                  '${e.source == 'manual' ? '' : ' · from ${e.source == 'sms' ? 'SMS' : 'app notification'}'}',
                ),
                trailing: Text(
                  money(e.amount, e.currency),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () => _editExpense(e),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
