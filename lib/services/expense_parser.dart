import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A spending transaction found in an SMS or a bank app notification.
class ParsedExpense {
  ParsedExpense({
    required this.amount,
    required this.currency,
    required this.merchant,
    required this.category,
    required this.occurredAt,
    required this.hash,
    required this.rawText,
  });

  final double amount;
  final String currency;
  final String merchant;
  final String category;
  final DateTime occurredAt;
  final String hash;
  final String rawText;

  @override
  String toString() =>
      'ParsedExpense($amount $currency @ $merchant [$category])';
}

/// Reads bank / card / UPI / wallet messages and pulls out debits.
///
/// Works on English messages from most banks and on common Dutch phrasing
/// (betaald, afgeschreven, betaling). Credits, OTPs, reminders and failed
/// payments are ignored.
class ExpenseParser {
  static final _ignore = RegExp(
    r'\b(otp|one[- ]time password|verification code|verificatiecode|will be debited|'
    r'due on|is due|payment due|min(imum)? amount due|declined|failed|unsuccessful|'
    r'reversed|refund(ed)?|cashback|credited to your|has been credited|received from|'
    r'request(ed)? money|collect request|e-?mandate|autopay (set ?up|registered)|'
    r'statement (is )?(generated|ready)|ontvangen van|bijgeschreven)\b',
    caseSensitive: false,
  );

  static final _debit = RegExp(
    r'\b(debited|debit|spent|paid|payment of|purchase|purchased|withdrawn|withdrawal|'
    r'sent|charged|txn|transaction|transferred to|used (at|for)|'
    r'betaald|betaling|afgeschreven|afschrijving|uitgave|pinbetaling|ideal)\b',
    caseSensitive: false,
  );

  static const _currencyToken =
      r'(rs\.?|inr|₹|eur|€|usd|us\$|\$|gbp|£|aed|sgd|chf)';
  static const _number = r'(\d(?:[\d,.]*\d)?)';

  static final _amountBefore = RegExp(
    '$_currencyToken\\s?$_number',
    caseSensitive: false,
  );
  static final _amountAfter = RegExp(
    '$_number\\s?$_currencyToken(?![a-z])',
    caseSensitive: false,
  );

  static final _merchantPatterns = <RegExp>[
    RegExp(
      r'\b(?:at|@)\s+([A-Za-z0-9][\w&\-\.\s\*/]{1,40})',
      caseSensitive: false,
    ),
    RegExp(
      r'\bto\s+(?:vpa\s+)?([A-Za-z0-9][\w&@\-\.\s\*/]{1,40})',
      caseSensitive: false,
    ),
    RegExp(
      r'\btowards\s+([A-Za-z0-9][\w&\-\.\s\*/]{1,40})',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:info|merchant)[:\s]+([A-Za-z0-9][\w&\-\.\s\*/]{1,40})',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:bij|aan)\s+([A-Za-z0-9][\w&\-\.\s\*/]{1,40})',
      caseSensitive: false,
    ),
  ];

  static final _merchantStop = RegExp(
    r'\s+(on|ref|refno|reference|using|via|from|avl|available|bal|balance|upi|imps|neft|'
    r'with|for|dated|date|txn|card|a/c|acct|account|is|was|not|if|op|met|van|call|sms)\b.*$|'
    r'[\.,;:]\s.*$|\s{2,}.*$',
    caseSensitive: false,
  );

  static const categoryKeywords = <String, List<String>>{
    'Groceries': [
      'albert heijn',
      'ah to go',
      'jumbo',
      'lidl',
      'aldi',
      'plus ',
      'dirk',
      'coop',
      'spar',
      'picnic',
      'crisp',
      'ekoplaza',
      'tesco',
      'sainsbury',
      'walmart',
      'costco',
      'bigbasket',
      'blinkit',
      'zepto',
      'dmart',
      'reliance fresh',
      'more supermarket',
      'grofers',
      'instamart',
      'supermarket',
      'grocery',
      'groceries',
      'kirana',
      'carrefour',
    ],
    'Dining': [
      'restaurant',
      'cafe',
      'café',
      'coffee',
      'starbucks',
      'mcdonald',
      'burger',
      'kfc',
      'domino',
      'pizza',
      'subway',
      'swiggy',
      'zomato',
      'thuisbezorgd',
      'uber eats',
      'deliveroo',
      'just eat',
      'bakery',
      'bar ',
      'eatery',
      'dhaba',
      'food',
    ],
    'Transport': [
      'uber',
      'ola',
      'lyft',
      'bolt',
      'rapido',
      'ns ',
      'ns.nl',
      'ov-chipkaart',
      'gvb',
      'ret ',
      'htm',
      'metro',
      'railway',
      'irctc',
      'shell',
      'bp ',
      'esso',
      'texaco',
      'tinq',
      'tango',
      'indian oil',
      'hpcl',
      'bharat petroleum',
      'fuel',
      'petrol',
      'parking',
      'q-park',
      'fastag',
      'toll',
      'taxi',
    ],
    'Shopping': [
      'amazon',
      'bol.com',
      'flipkart',
      'myntra',
      'ajio',
      'zalando',
      'h&m',
      'zara',
      'primark',
      'hema',
      'action',
      'ikea',
      'decathlon',
      'mediamarkt',
      'coolblue',
      'croma',
      'nykaa',
      'kruidvat',
      'etos',
      'shop',
      'store',
      'mall',
    ],
    'Bills & Utilities': [
      'electricity',
      'energy',
      'vattenfall',
      'eneco',
      'essent',
      'water',
      'gas ',
      'broadband',
      'internet',
      'ziggo',
      'kpn',
      'odido',
      't-mobile',
      'vodafone',
      'airtel',
      'jio',
      'vi ',
      'bsnl',
      'recharge',
      'postpaid',
      'insurance',
      'verzekering',
      'lic ',
      'rent',
      'huur',
      'gemeente',
      'belasting',
      'tax',
      'bescom',
      'tata power',
      'adani',
    ],
    'Subscriptions': [
      'netflix',
      'spotify',
      'prime video',
      'amazon prime',
      'disney',
      'hotstar',
      'youtube',
      'apple.com',
      'icloud',
      'google play',
      'google one',
      'videoland',
      'hbo',
      'chatgpt',
      'openai',
      'claude',
      'anthropic',
      'microsoft',
      'adobe',
      'subscription',
      'membership',
    ],
    'Health': [
      'pharmacy',
      'apotheek',
      'chemist',
      'medical',
      'hospital',
      'clinic',
      'doctor',
      'huisarts',
      'tandarts',
      'dentist',
      'apollo',
      'medplus',
      'pharmeasy',
      '1mg',
      'gym',
      'basic-fit',
      'fitness',
      'cult.fit',
    ],
    'Kids & Education': [
      'school',
      'tuition',
      'class',
      'academy',
      'kinderopvang',
      'daycare',
      'creche',
      'toys',
      'intertoys',
      'books',
      'course',
      'udemy',
      'byju',
      'swimming',
      'zwemles',
    ],
    'Travel': [
      'airline',
      'airways',
      'klm',
      'transavia',
      'ryanair',
      'easyjet',
      'indigo',
      'air india',
      'vistara',
      'booking.com',
      'airbnb',
      'hotel',
      'makemytrip',
      'goibibo',
      'expedia',
      'agoda',
      'oyo',
    ],
    'Entertainment': [
      'pathe',
      'pathé',
      'cinema',
      'bookmyshow',
      'pvr',
      'inox',
      'concert',
      'ticketmaster',
      'steam',
      'playstation',
      'xbox',
      'nintendo',
    ],
    'Cash': ['atm', 'cash withdrawal', 'geldautomaat', 'withdrawn'],
    'Transfers': [
      'transferred to',
      'sent to',
      'tikkie',
      'paypal',
      'wise',
      'revolut',
    ],
  };

  static String categorize(String text) {
    final t = ' ${text.toLowerCase()} ';
    for (final entry in categoryKeywords.entries) {
      for (final k in entry.value) {
        if (t.contains(k)) return entry.key;
      }
    }
    return 'Other';
  }

  static String _normalizeCurrency(String token) {
    final t = token.toLowerCase().replaceAll('.', '');
    if (t == 'rs' || t == 'inr' || t == '₹') return 'INR';
    if (t == 'eur' || t == '€') return 'EUR';
    if (t == 'usd' || t == r'$' || t == r'us$') return 'USD';
    if (t == 'gbp' || t == '£') return 'GBP';
    return t.toUpperCase();
  }

  /// Parses "1,234.56", "1.234,56", "12,50", "1 234" and "2500".
  static double? parseAmount(String raw) {
    var s = raw.replaceAll(RegExp(r'\s'), '');
    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    if (lastDot >= 0 && lastComma >= 0) {
      if (lastComma > lastDot) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (lastComma >= 0) {
      final decimals = s.length - lastComma - 1;
      s = decimals == 3 && s.indexOf(',') == lastComma && s.length > 4
          ? s.replaceAll(',', '')
          : (decimals <= 2 ? s.replaceAll(',', '.') : s.replaceAll(',', ''));
    } else if (lastDot >= 0) {
      final decimals = s.length - lastDot - 1;
      if (decimals == 3 && s.length > 4) s = s.replaceAll('.', '');
    }
    return double.tryParse(s);
  }

  static String? extractMerchant(String text) {
    for (final p in _merchantPatterns) {
      for (final m in p.allMatches(text)) {
        var name = m.group(1)!.replaceFirst(_merchantStop, '').trim();
        name = name.replaceAll(RegExp(r'\s+'), ' ');
        if (name.length < 2) continue;
        if (RegExp(
          r'^(?:(?:your|you|the|a|an|card|account|a/c|acct|ac|xx\w*)\b|\d)',
          caseSensitive: false,
        ).hasMatch(name)) {
          continue;
        }
        if (RegExp(r'^\d+[-/]').hasMatch(name)) continue;
        return name.length > 40 ? name.substring(0, 40) : name;
      }
    }
    return null;
  }

  /// Returns a debit found in [text], or null if it isn't a spending message.
  static ParsedExpense? parse(
    String text, {
    required DateTime receivedAt,
    String sender = '',
  }) {
    final body = text.replaceAll('\n', ' ').trim();
    if (body.isEmpty) return null;
    if (_ignore.hasMatch(body)) return null;
    if (!_debit.hasMatch(body)) return null;

    final mb = _amountBefore.firstMatch(body);
    final m = mb ?? _amountAfter.firstMatch(body);
    if (m == null) return null;
    final before = mb != null;
    final currency = _normalizeCurrency(before ? m.group(1)! : m.group(2)!);
    final amount = parseAmount(before ? m.group(2)! : m.group(1)!);
    if (amount == null || amount <= 0 || amount > 10000000) return null;

    final merchant = extractMerchant(body) ?? _senderLabel(sender);
    final category = categorize('$merchant $body');
    final hash = sha1
        .convert(
          utf8.encode('${receivedAt.millisecondsSinceEpoch ~/ 60000}|$body'),
        )
        .toString();
    return ParsedExpense(
      amount: amount,
      currency: currency,
      merchant: merchant,
      category: category,
      occurredAt: receivedAt,
      hash: hash,
      rawText: body.length > 500 ? body.substring(0, 500) : body,
    );
  }

  static String _senderLabel(String sender) {
    if (sender.isEmpty) return 'Unknown';
    final parts = sender.split(RegExp(r'[-.]'));
    return parts.last.isEmpty ? sender : parts.last;
  }
}
