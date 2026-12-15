import 'package:family_planner/services/expense_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t = DateTime(2026, 12, 10, 14, 30);
  ParsedExpense? p(String s) =>
      ExpenseParser.parse(s, receivedAt: t, sender: 'AD-HDFCBK');

  group('debits are found', () {
    test('Indian card spend', () {
      final e = p(
        'Rs.1,250.00 spent on HDFC Bank Card x1234 at AMAZON PAY on 10-12-26. Avl bal Rs 5000',
      );
      expect(e, isNotNull);
      expect(e!.amount, 1250.0);
      expect(e.currency, 'INR');
      expect(e.merchant.toLowerCase(), contains('amazon'));
      expect(e.category, 'Shopping');
    });

    test('UPI debit to VPA', () {
      final e = p(
        'Sent Rs.450.00 From HDFC Bank A/C x1234 To SWIGGY On 10/12/26 Ref 1234567',
      );
      expect(e!.amount, 450);
      expect(e.merchant, 'SWIGGY');
      expect(e.category, 'Dining');
    });

    test('INR debited with A/c wording', () {
      final e = p(
        'INR 2,000.00 debited from A/c XX1234 on 10-Dec-26 towards BigBasket. UPI Ref 9988',
      );
      expect(e!.amount, 2000);
      expect(e.category, 'Groceries');
    });

    test('Euro card payment', () {
      final e = p('You paid €23,45 at Albert Heijn 1234 Amsterdam');
      expect(e!.amount, 23.45);
      expect(e.currency, 'EUR');
      expect(e.category, 'Groceries');
    });

    test('Dutch bank notification', () {
      final e = p('Betaling van € 12,50 aan Thuisbezorgd.nl is afgeschreven');
      expect(e!.amount, 12.5);
      expect(e.category, 'Dining');
    });

    test('European thousands', () {
      final e = p('EUR 1.234,56 betaald bij IKEA Delft');
      expect(e!.amount, 1234.56);
      expect(e.category, 'Shopping');
    });

    test('ATM withdrawal', () {
      final e = p('Rs 5000 withdrawn at ATM SBI MG Road on 10-12-26');
      expect(e!.amount, 5000);
      expect(e.category, 'Cash');
    });

    test('Subscription', () {
      final e = p('Your card ending 1234 was charged USD 15.49 by NETFLIX.COM');
      expect(e!.amount, 15.49);
      expect(e.currency, 'USD');
      expect(e.category, 'Subscriptions');
    });
  });

  group('non-spending messages are ignored', () {
    for (final s in [
      '123456 is your OTP for transaction of Rs 500 at Amazon. Do not share.',
      'Rs 2,000 credited to your A/c XX1234 by NEFT from ACME',
      'Your credit card payment of Rs 15,000 is due on 15-Dec',
      'Rs 999 will be debited on 12-Dec for your Netflix e-mandate',
      'Transaction of Rs 300 at ZOMATO declined due to insufficient balance',
      'Refund of Rs 250 processed to your card',
      'Hey are we still on for dinner at 8?',
      'Your package has shipped and will arrive Tuesday',
    ]) {
      test(s, () => expect(p(s), isNull));
    }
  });

  test('amount formats', () {
    expect(ExpenseParser.parseAmount('1,234.56'), 1234.56);
    expect(ExpenseParser.parseAmount('1.234,56'), 1234.56);
    expect(ExpenseParser.parseAmount('12,50'), 12.5);
    expect(ExpenseParser.parseAmount('1,00,000.00'), 100000);
    expect(ExpenseParser.parseAmount('2500'), 2500);
    expect(ExpenseParser.parseAmount('1,500'), 1500);
  });

  test('same message gives same hash so it is not imported twice', () {
    const s = 'Rs.100 spent at Cafe Coffee Day';
    expect(p(s)!.hash, p(s)!.hash);
  });
}
