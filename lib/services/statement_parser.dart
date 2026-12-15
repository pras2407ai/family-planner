import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'expense_parser.dart';

/// One transaction read from a bank statement (CSV or PDF).
class StatementRow {
  StatementRow({
    required this.date,
    required this.amount,
    required this.debit,
    required this.currency,
    required this.merchant,
    required this.description,
    required this.category,
    required this.hash,
  });

  final DateTime date;
  final double amount;

  /// true = money going out (an expense). Credits are shown but not imported.
  final bool debit;
  final String currency;
  String merchant;
  final String description;
  String category;
  final String hash;

  /// Moves to a savings or own account. Shown, but unticked by default.
  bool get looksLikeOwnTransfer =>
      StatementParser._ownTransfer.hasMatch('$merchant $description');

  @override
  String toString() =>
      'StatementRow(${date.toIso8601String().substring(0, 10)} '
      '${debit ? '-' : '+'}$amount $currency $merchant [$category])';
}

class StatementResult {
  StatementResult(this.rows, this.format);
  final List<StatementRow> rows;

  /// Which bank layout was recognised, for the preview screen.
  final String format;

  List<StatementRow> get debits => rows.where((r) => r.debit).toList();
}

/// Reads bank statement exports: ING, ABN AMRO, Rabobank, bunq, Revolut and
/// most other CSVs (by their column names, or by guessing from the content),
/// plus text lines from statement PDFs.
class StatementParser {
  static final _ownTransfer = RegExp(
    r'spaarrekening|savings|sparen|spaardoel|eigen rekening|own account|'
    r'oranje spaar|bunq savings|vault|beleggings|creditcard aflossing|'
    r'aflossing creditcard|top-?up',
    caseSensitive: false,
  );

  // ------------------------------------------------------------ dates

  static const _months = {
    'jan': 1, 'januari': 1, 'january': 1, //
    'feb': 2, 'februari': 2, 'february': 2,
    'mrt': 3, 'maart': 3, 'mar': 3, 'march': 3,
    'apr': 4, 'april': 4,
    'mei': 5, 'may': 5,
    'jun': 6, 'juni': 6, 'june': 6,
    'jul': 7, 'juli': 7, 'july': 7,
    'aug': 8, 'augustus': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'okt': 10, 'oct': 10, 'oktober': 10, 'october': 10,
    'nov': 11, 'november': 11,
    'dec': 12, 'december': 12,
  };

  static final _dIso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})');
  static final _dCompact = RegExp(r'^(20\d{2})(\d{2})(\d{2})$');
  static final _dDmy = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})');
  static final _dDm = RegExp(r'^(\d{1,2})[-/.](\d{1,2})(?![-/.\d])');
  static final _dText = RegExp(
    r'^(\d{1,2})\s*([a-z]{3,9})\.?(?:\s*(\d{4}))?(?![a-z])',
    caseSensitive: false,
  );

  /// Day-first dates (Dutch/European), ISO dates and 20261103.
  /// [year] fills in dates written without one ("03-11", "3 nov").
  static DateTime? parseDate(String raw, {int? year}) {
    final s = raw.trim();
    RegExpMatch? m;
    DateTime? make(int y, int mo, int d) {
      if (y < 100) y += 2000;
      if (mo < 1 || mo > 12 || d < 1 || d > 31 || y < 1990 || y > 2100) {
        return null;
      }
      final dt = DateTime(y, mo, d, 12);
      return dt.month == mo ? dt : null;
    }

    if ((m = _dCompact.firstMatch(s)) != null) {
      return make(
        int.parse(m!.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    if ((m = _dIso.firstMatch(s)) != null) {
      return make(
        int.parse(m!.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    if ((m = _dDmy.firstMatch(s)) != null) {
      return make(
        int.parse(m!.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
    }
    if ((m = _dText.firstMatch(s)) != null) {
      final mo = _months[m!.group(2)!.toLowerCase()];
      final y = m.group(3) != null ? int.parse(m.group(3)!) : year;
      if (mo != null && y != null) return make(y, mo, int.parse(m.group(1)!));
    }
    if (year != null && (m = _dDm.firstMatch(s)) != null) {
      return make(year, int.parse(m!.group(2)!), int.parse(m.group(1)!));
    }
    return null;
  }

  // ------------------------------------------------------------ amounts

  static final _amountCell = RegExp(
    r'^([+-])?\s*(?:€|eur)?\s*([+-])?\s*(\d{1,3}(?:[.,\s]\d{3})*(?:[.,]\d{1,2})|\d+(?:[.,]\d{1,2})?)'
    r'\s*(?:€|eur)?\s*(-|\+|af|bij|d|c|cr|dr|debit|credit)?$',
    caseSensitive: false,
  );

  /// Parses an amount cell. Returns (value, sign) where sign is -1 for
  /// "-12,50" / "12,50 Af", +1 for "+12,50" / "12,50 Bij", 0 if unsigned.
  static (double, int)? parseAmountCell(String raw) {
    final m = _amountCell.firstMatch(raw.trim());
    if (m == null) return null;
    final v = ExpenseParser.parseAmount(m.group(3)!.replaceAll(' ', ''));
    if (v == null) return null;
    final pre = m.group(1) ?? m.group(2);
    final post = (m.group(4) ?? '').toLowerCase();
    var sign = 0;
    if (pre == '-' || ['-', 'af', 'd', 'dr', 'debit'].contains(post)) sign = -1;
    if (pre == '+' || ['+', 'bij', 'c', 'cr', 'credit'].contains(post)) {
      sign = 1;
    }
    return (v, sign);
  }

  // ------------------------------------------------------------ CSV

  static List<List<String>> _csv(String text, String sep) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          cell.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == sep) {
        row.add(cell.toString().trim());
        cell.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(cell.toString().trim());
        cell.clear();
        if (row.any((x) => x.isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
    }
    row.add(cell.toString().trim());
    if (row.any((x) => x.isNotEmpty)) rows.add(row);
    return rows;
  }

  static String _separator(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .take(6)
        .toList();
    var best = ',';
    var bestScore = -1;
    for (final sep in ['\t', ';', ',', '|']) {
      final counts = lines
          .map((l) => _csv(l, sep).firstOrNull?.length ?? 0)
          .toList();
      if (counts.isEmpty) continue;
      final min = counts.reduce((a, b) => a < b ? a : b);
      if (min > bestScore) {
        bestScore = min;
        best = sep;
      }
    }
    return best;
  }

  static String _norm(String h) =>
      h.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static int _col(
    List<String> header,
    List<String> names, {
    List<String> avoid = const [],
  }) {
    final h = header.map(_norm).toList();
    for (final n in names) {
      final i = h.indexOf(n);
      if (i >= 0) return i;
    }
    for (final n in names) {
      for (var i = 0; i < h.length; i++) {
        if (h[i].contains(n) && !avoid.any(h[i].contains)) return i;
      }
    }
    return -1;
  }

  static StatementResult parseCsv(String text) {
    text = text.replaceFirst('﻿', '');
    final rows = _csv(text, _separator(text));
    if (rows.isEmpty) return StatementResult([], 'Empty file');

    // ABN AMRO .TAB export: no header, 8 columns, date as 20261103.
    final first = rows.first;
    if (first.length >= 8 && _dCompact.hasMatch(first[2])) {
      return _build(
        rows,
        format: 'ABN AMRO',
        date: 2,
        amount: 6,
        merchant: -1,
        description: 7,
        currency: 1,
      );
    }

    for (var hi = 0; hi < rows.length && hi < 10; hi++) {
      final h = rows[hi];
      final date = _col(
        h,
        [
          'datum',
          'date',
          'boekingsdatum',
          'transactiedatum',
          'transaction date',
          'booking date',
          'completed date',
          'started date',
          'transactiondate',
        ],
        avoid: ['rente', 'interest', 'value'],
      );
      final amount = _col(
        h,
        [
          'bedrag (eur)',
          'bedrag',
          'amount',
          'transactiebedrag',
          'amount (eur)',
        ],
        avoid: ['saldo', 'balance', 'fee', 'orig'],
      );
      final debitCol = _col(h, [
        'debit',
        'af',
        'uitgaven',
        'money out',
        'paid out',
      ]);
      final creditCol = _col(h, [
        'credit',
        'bij',
        'inkomsten',
        'money in',
        'paid in',
      ]);
      if (date < 0 || (amount < 0 && (debitCol < 0 || creditCol < 0))) continue;

      final sign = _col(h, [
        'af bij',
        'af/bij',
        'debit/credit',
        'credit/debit',
        'd/c',
      ]);
      final merchant = _col(
        h,
        [
          'naam / omschrijving',
          'naam tegenpartij',
          'tegenpartij',
          'name',
          'counterparty',
          'payee',
          'beneficiary',
          'merchant',
          'naam',
        ],
        avoid: ['iban', 'rekening', 'account'],
      );
      final description = _col(h, [
        'mededelingen',
        'omschrijving-1',
        'omschrijving',
        'description',
        'reference',
        'notes',
        'memo',
      ]);
      final currency = _col(h, ['munt', 'currency', 'valuta']);
      final state = _col(h, ['state', 'status']);
      final hs = h.map(_norm).join(' ');
      final format = hs.contains('naam / omschrijving')
          ? 'ING'
          : hs.contains('naam tegenpartij')
          ? 'Rabobank'
          : hs.contains('started date')
          ? 'Revolut'
          : hs.contains('counterparty')
          ? 'bunq'
          : 'CSV';
      return _build(
        rows.sublist(hi + 1),
        format: format,
        date: date,
        amount: amount,
        debitCol: amount < 0 ? debitCol : -1,
        creditCol: amount < 0 ? creditCol : -1,
        sign: sign,
        merchant: merchant,
        description: description,
        currency: currency,
        state: state,
      );
    }
    return _guessCsv(rows);
  }

  /// No usable header: find the date, amount and text columns by content.
  static StatementResult _guessCsv(List<List<String>> rows) {
    final width = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    int best(bool Function(String) test, {Set<int> skip = const {}}) {
      var bi = -1;
      var bs = 0.5;
      for (var c = 0; c < width; c++) {
        if (skip.contains(c)) continue;
        final cells = rows.where((r) => c < r.length && r[c].isNotEmpty);
        if (cells.isEmpty) continue;
        final s = cells.where((r) => test(r[c])).length / rows.length;
        if (s > bs) {
          bs = s;
          bi = c;
        }
      }
      return bi;
    }

    final date = best((s) => parseDate(s) != null);
    if (date < 0) return StatementResult([], 'Unknown layout');
    final amount = best(
      (s) => parseAmountCell(s) != null && parseDate(s) == null,
      skip: {date},
    );
    if (amount < 0) return StatementResult([], 'Unknown layout');
    var text = -1;
    var longest = 0.0;
    for (var c = 0; c < width; c++) {
      if (c == date || c == amount) continue;
      final cells = rows.where((r) => c < r.length).map((r) => r[c]).toList();
      final letters = cells.where((s) => RegExp('[a-zA-Z]{3}').hasMatch(s));
      if (letters.length < rows.length / 2) continue;
      final avg = letters.fold<int>(0, (a, s) => a + s.length) / cells.length;
      if (avg > longest) {
        longest = avg;
        text = c;
      }
    }
    return _build(
      rows,
      format: 'CSV',
      date: date,
      amount: amount,
      merchant: -1,
      description: text,
    );
  }

  static StatementResult _build(
    List<List<String>> rows, {
    required String format,
    required int date,
    required int amount,
    int debitCol = -1,
    int creditCol = -1,
    int sign = -1,
    int merchant = -1,
    int description = -1,
    int currency = -1,
    int state = -1,
  }) {
    String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i] : '';
    // When some amounts carry a minus sign, unsigned ones are money in.
    final signed =
        amount >= 0 &&
        sign < 0 &&
        rows.any((r) => parseAmountCell(at(r, amount))?.$2 == -1);
    final out = <StatementRow>[];
    final seen = <String, int>{};
    for (final r in rows) {
      final d = parseDate(at(r, date));
      if (d == null) continue;
      final st = at(r, state).toLowerCase();
      if (RegExp(r'revert|declin|fail|cancel').hasMatch(st)) continue;

      double? value;
      var s = 0;
      if (amount >= 0) {
        final a = parseAmountCell(at(r, amount));
        if (a == null) continue;
        value = a.$1;
        s = a.$2;
      } else {
        final out = parseAmountCell(at(r, debitCol));
        final inn = parseAmountCell(at(r, creditCol));
        if (out != null && out.$1 > 0) {
          value = out.$1;
          s = -1;
        } else if (inn != null && inn.$1 > 0) {
          value = inn.$1;
          s = 1;
        } else {
          continue;
        }
      }
      if (sign >= 0) {
        final v = _norm(at(r, sign));
        if (v.startsWith('af') || v.startsWith('d')) s = -1;
        if (v.startsWith('bij') || v.startsWith('c')) s = 1;
      }
      if (value == 0) continue;
      if (s == 0 && signed) s = 1;

      final desc = at(r, description);
      var name = at(r, merchant);
      if (name.isEmpty ||
          RegExp(r'^[A-Z]{2}\d{2}[A-Z0-9]{8,}$').hasMatch(name)) {
        name = cleanMerchant(desc);
      }
      out.add(
        _row(
          date: d,
          amount: value,
          debit: s <= 0,
          currency: at(r, currency).isEmpty
              ? 'EUR'
              : at(r, currency).toUpperCase(),
          merchant: name,
          description: desc,
          seen: seen,
        ),
      );
    }
    return StatementResult(out, format);
  }

  /// Pulls a readable payee name out of a bank's description text.
  static String cleanMerchant(String desc) {
    final d = desc.replaceAll(RegExp(r'\s+'), ' ').trim();
    final patterns = [
      RegExp(r'/NAME/([^/]+)', caseSensitive: false),
      RegExp(
        r'Naam:\s*(.+?)(?:\s+(?:Omschrijving|IBAN|Kenmerk|Machtiging):|$)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:BEA|GEA|eCom|POS)[, ]+(?:Apple Pay|Google Pay|Betaalpas|NR:\S+)?\s*(.+?)(?:,PAS|\s+NR:|$)',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(d);
      final g = m?.group(1)?.trim();
      if (g != null && g.length >= 2) return _trim(g);
    }
    return _trim(d);
  }

  static String _trim(String s) {
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 40 ? s.substring(0, 40).trim() : s;
  }

  static StatementRow _row({
    required DateTime date,
    required double amount,
    required bool debit,
    required String currency,
    required String merchant,
    required String description,
    required Map<String, int> seen,
  }) {
    final name = merchant.trim().isEmpty ? 'Unknown' : _trim(merchant);
    final key =
        '${date.toIso8601String().substring(0, 10)}|${amount.toStringAsFixed(2)}|'
        '${debit ? 'd' : 'c'}|${name.toLowerCase()}|${description.toLowerCase()}';
    final n = (seen[key] ?? 0) + 1;
    seen[key] = n;
    final row = StatementRow(
      date: date,
      amount: amount,
      debit: debit,
      currency: currency.length == 3 ? currency : 'EUR',
      merchant: name,
      description: description.length > 300
          ? description.substring(0, 300)
          : description,
      category: ExpenseParser.categorize('$name $description'),
      hash: sha1.convert(utf8.encode('stmt|$key|$n')).toString(),
    );
    if (row.looksLikeOwnTransfer) row.category = 'Transfers';
    return row;
  }

  // ------------------------------------------------------------ PDF

  static final _skipLine = RegExp(
    r'\b(saldo|balance|totaal|total|subtotal|vorig|nieuw saldo|opening|closing|'
    r'pagina|page \d|rentedatum)\b',
    caseSensitive: false,
  );
  static const _debitHeads = {
    'af',
    'debit',
    'debet',
    'uitgaven',
    'afschrijvingen',
    'bedrag af',
    'money out',
    'paid out',
    'withdrawals',
  };
  static const _creditHeads = {
    'bij',
    'credit',
    'inkomsten',
    'bijschrijvingen',
    'bedrag bij',
    'money in',
    'paid in',
    'deposits',
  };

  /// [lines] come from the parse-statement server function:
  /// `[{page, y, items: [{x, w, t}]}]`, top to bottom.
  static StatementResult parsePdfLines(List<dynamic> lines) {
    final ls = [
      for (final l in lines)
        [
          for (final it in (l['items'] as List))
            (
              x: (it['x'] as num).toDouble(),
              r:
                  (it['x'] as num).toDouble() +
                  ((it['w'] as num?) ?? 0).toDouble(),
              t: (it['t'] as String).trim(),
            ),
        ],
    ];

    // Year for dates printed without one.
    int? year;
    for (final l in ls.take(40)) {
      final m = RegExp(r'\b(20\d{2})\b')
          .firstMatch(l.map((i) => i.t).join(' '));
      if (m != null) {
        year = int.parse(m.group(1)!);
        break;
      }
    }

    double? debitR, creditR;
    final out = <StatementRow>[];
    final seen = <String, int>{};
    ({DateTime date, double amount, int sign, double r, List<String> text})?
    cur;

    void flush() {
      final c = cur;
      cur = null;
      if (c == null) return;
      var s = c.sign;
      if (s == 0 && debitR != null && creditR != null) {
        s = (c.r - debitR).abs() <= (c.r - creditR).abs() ? -1 : 1;
      }
      final desc = c.text.join(' ');
      out.add(
        _row(
          date: c.date,
          amount: c.amount,
          debit: s <= 0,
          currency: 'EUR',
          merchant: cleanMerchant(desc),
          description: desc,
          seen: seen,
        ),
      );
    }

    for (final items in ls) {
      if (items.isEmpty) continue;
      final lower = items.map((i) => i.t.toLowerCase()).toList();
      // Column header: remember where the debit and credit columns are.
      final di = lower.indexWhere(_debitHeads.contains);
      final ci = lower.indexWhere(_creditHeads.contains);
      if (di >= 0 && ci >= 0) {
        flush();
        debitR = items[di].r;
        creditR = items[ci].r;
        continue;
      }
      final text = items.map((i) => i.t).join(' ');
      final d = parseDate(text, year: year);
      final amounts = [
        for (final i in items)
          if (parseAmountCell(i.t) case final a?)
            if (RegExp(r'[.,]\d{2}\b').hasMatch(i.t) && parseDate(i.t) == null)
              (a: a, r: i.r),
      ];
      if (d != null && amounts.isNotEmpty && !_skipLine.hasMatch(text)) {
        flush();
        // With debit/credit columns, take the amount sitting in one of them;
        // otherwise the first amount (the last one is often the balance).
        var pick = amounts.first;
        if (debitR != null && creditR != null) {
          double dist(double r) => [
            (r - debitR!).abs(),
            (r - creditR!).abs(),
          ].reduce((a, b) => a < b ? a : b);
          pick = amounts.reduce((a, b) => dist(a.r) <= dist(b.r) ? a : b);
        }
        final words = <String>[
          for (final i in items)
            if (parseAmountCell(i.t) == null) i.t,
        ];
        // Drop the leading date(s) from the description.
        var desc = words.join(' ');
        for (var k = 0; k < 2; k++) {
          final m = RegExp(
            r'^(\d{1,2}[-/.]\d{1,2}(?:[-/.]\d{2,4})?|\d{4}-\d{2}-\d{2}|\d{1,2}\s*[a-z]{3,9}\.?(?:\s*\d{4})?)\s*',
            caseSensitive: false,
          ).firstMatch(desc);
          if (m == null) break;
          desc = desc.substring(m.end);
        }
        cur = (
          date: d,
          amount: pick.a.$1,
          sign: pick.a.$2,
          r: pick.r,
          text: [if (desc.trim().isNotEmpty) desc.trim()],
        );
      } else if (cur != null && amounts.isEmpty && d == null) {
        // Continuation line of the description.
        if (cur!.text.length < 3 && !_skipLine.hasMatch(text)) {
          cur!.text.add(text);
        }
      } else {
        flush();
      }
    }
    flush();
    return StatementResult(out, 'PDF');
  }
}
