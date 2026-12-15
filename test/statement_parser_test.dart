import 'dart:convert';
import 'dart:io';

import 'package:family_planner/services/statement_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ING CSV with Af/Bij column', () {
    const csv = '''"Datum";"Naam / Omschrijving";"Rekening";"Tegenrekening";"Code";"Af Bij";"Bedrag (EUR)";"Mutatiesoort";"Mededelingen";"Saldo na mutatie";"Tag"
"20261103";"Albert Heijn 1234";"NL01INGB0001234567";"";"BA";"Af";"45,67";"Betaalautomaat";"Pasvolgnr: 001 03-11-2026 14:05";"1.234,56";""
"20261104";"Werkgever BV";"NL01INGB0001234567";"NL02ABNA0123456789";"OV";"Bij";"3.250,00";"Overschrijving";"Salaris november";"4.484,56";""
"20261105";"Naar Oranje Spaarrekening V12345";"NL01INGB0001234567";"";"GT";"Af";"500,00";"Online bankieren";"";"3.984,56";""
"20261105";"Albert Heijn 1234";"NL01INGB0001234567";"";"BA";"Af";"45,67";"Betaalautomaat";"Pasvolgnr: 001 03-11-2026 14:05";"1.234,56";""''';
    final r = StatementParser.parseCsv(csv);
    expect(r.format, 'ING');
    expect(r.rows.length, 4);
    expect(r.debits.length, 3);
    final ah = r.rows.first;
    expect(ah.amount, 45.67);
    expect(ah.merchant, 'Albert Heijn 1234');
    expect(ah.category, 'Groceries');
    expect(ah.date, DateTime(2026, 11, 3, 12));
    expect(r.rows[1].debit, isFalse);
    expect(r.rows[2].looksLikeOwnTransfer, isTrue);
    expect(r.rows[2].category, 'Transfers');
  });

  test('same file twice gives the same ids, so nothing is imported twice', () {
    const csv = '''Date;Amount;Name;Description
2026-11-03;-4,50;Coffee Co;latte
2026-11-03;-4,50;Coffee Co;latte''';
    final a = StatementParser.parseCsv(csv).rows;
    final b = StatementParser.parseCsv(csv).rows;
    expect(a.length, 2);
    expect(a[0].hash, isNot(a[1].hash)); // two real coffees
    expect(a.map((e) => e.hash), b.map((e) => e.hash));
  });

  test('Rabobank CSV', () {
    const csv = '''"IBAN/BBAN","Munt","BIC","Volgnr","Datum","Rentedatum","Bedrag","Saldo na trn","Tegenrekening IBAN/BBAN","Naam tegenpartij","Naam uiteindelijke partij","Naam initiërende partij","BIC tegenpartij","Code","Batch ID","Transactiereferentie","Machtigingskenmerk","Incassant ID","Betalingskenmerk","Omschrijving-1","Omschrijving-2","Omschrijving-3","Reden retour","Oorspr bedrag","Oorspr munt","Koers"
"NL11RABO0123456789","EUR","RABONL2U","000000000000001234","2026-11-03","2026-11-03","-23,40","+1234,56","","Jumbo Utrecht","","","","bc","","","","","","Betaalautomaat 14:05 pasnr. 123","","","","","",""
"NL11RABO0123456789","EUR","RABONL2U","000000000000001235","2026-11-04","2026-11-04","+100,00","+1334,56","NL22INGB0001111111","J Jansen","","","","cb","","","","","","Terugbetaling","","","","","",""''';
    final r = StatementParser.parseCsv(csv);
    expect(r.format, 'Rabobank');
    expect(r.rows.length, 2);
    expect(r.rows[0].merchant, 'Jumbo Utrecht');
    expect(r.rows[0].amount, 23.40);
    expect(r.rows[0].debit, isTrue);
    expect(r.rows[1].debit, isFalse);
  });

  test('ABN AMRO tab export', () {
    const tab =
        '123456789\tEUR\t20261103\t1000,00\t954,33\t20261103\t-45,67\tBEA, Apple Pay                   Albert Heijn 1234,PAS123  NR:AB12CD   03.11.26/14:05 AMSTERDAM\n'
        '123456789\tEUR\t20261104\t954,33\t854,33\t20261104\t-100,00\t/TRTP/SEPA Incasso algemeen doorlopend/CSID/NL00ZZZ/NAME/Vattenfall Klantenservice N.V./MARF/123/REMI/Termijnbedrag/EREF/X\n';
    final r = StatementParser.parseCsv(tab);
    expect(r.format, 'ABN AMRO');
    expect(r.rows.map((e) => e.merchant), [
      'Albert Heijn 1234',
      'Vattenfall Klantenservice N.V.',
    ]);
    expect(r.debits.length, 2);
    expect(r.rows[1].amount, 100);
  });

  test('bunq CSV uses the name, not the IBAN', () {
    const csv = '''"Date";"Interest Date";"Amount";"Account";"Counterparty";"Name";"Description"
"2026-11-03";"2026-11-03";"-12,99";"NL00BUNQ0123456789";"NL00ABNA0987654321";"Spotify AB";"Spotify subscription"''';
    final r = StatementParser.parseCsv(csv);
    expect(r.format, 'bunq');
    expect(r.rows.single.merchant, 'Spotify AB');
    expect(r.rows.single.amount, 12.99);
    expect(r.rows.single.debit, isTrue);
  });

  test('Revolut CSV skips reverted payments and treats top-ups as credits', () {
    const csv = '''Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance
CARD_PAYMENT,Current,2026-11-03 10:11:12,2026-11-04 09:00:00,Albert Heijn,-23.40,0.00,EUR,COMPLETED,100.00
TOPUP,Current,2026-11-02 10:00:00,2026-11-02 10:00:01,Top-Up by *1234,500.00,0.00,EUR,COMPLETED,600.00
CARD_PAYMENT,Current,2026-11-05 10:11:12,2026-11-05 11:00:00,Bol.com,-15.00,0.00,EUR,REVERTED,600.00''';
    final r = StatementParser.parseCsv(csv);
    expect(r.format, 'Revolut');
    expect(r.rows.length, 2);
    expect(r.debits.single.merchant, 'Albert Heijn');
    expect(r.debits.single.amount, 23.40);
  });

  test('unknown CSV without header is read by content', () {
    const csv = '''03/11/2026,Corner Bakery Amsterdam,-3.20
04/11/2026,Shell Station A10,-60.00
05/11/2026,Refund Zalando,25.00''';
    final r = StatementParser.parseCsv(csv);
    expect(r.rows.length, 3);
    expect(r.debits.length, 2);
    expect(r.debits[1].merchant, 'Shell Station A10');
  });

  test('PDF lines: debit and credit read from column position', () {
    final lines = jsonDecode(
      File('test/fixtures/ing_pdf_lines.json').readAsStringSync(),
    ) as List;
    final r = StatementParser.parsePdfLines(lines);
    expect(r.rows.length, 4);
    expect(r.rows.map((e) => e.debit), [true, false, true, true]);
    expect(r.rows[0].merchant, 'Albert Heijn 1234 AMSTERDAM');
    expect(r.rows[3].amount, 1013.99);
    expect(r.rows[1].amount, 3250);
  });

  test('PDF lines with signs and dates without a year', () {
    final lines = [
      {
        'page': 1,
        'y': 800,
        'items': [
          {'x': 40, 'w': 200, 't': 'Statement November 2026'},
        ],
      },
      {
        'page': 1,
        'y': 780,
        'items': [
          {'x': 40, 'w': 30, 't': '3 nov'},
          {'x': 100, 'w': 100, 't': 'Kruidvat 123'},
          {'x': 400, 'w': 40, 't': '-8,99'},
          {'x': 480, 'w': 50, 't': '991,01'},
        ],
      },
      {
        'page': 1,
        'y': 760,
        'items': [
          {'x': 100, 'w': 100, 't': 'Utrecht NLD'},
        ],
      },
      {
        'page': 1,
        'y': 740,
        'items': [
          {'x': 40, 'w': 30, 't': 'Nieuw saldo'},
          {'x': 480, 'w': 50, 't': '991,01'},
        ],
      },
    ];
    final r = StatementParser.parsePdfLines(lines);
    expect(r.rows.length, 1);
    expect(r.rows.single.date, DateTime(2026, 11, 3, 12));
    expect(r.rows.single.amount, 8.99);
    expect(r.rows.single.debit, isTrue);
    expect(r.rows.single.description, 'Kruidvat 123 Utrecht NLD');
  });
}
