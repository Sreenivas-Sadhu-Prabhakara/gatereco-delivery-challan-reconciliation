import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/domain/rules.dart';

/// The e-way bill is the one place this tool touches a statutory document, and
/// the only honest thing it can do offline is look at the shape of a number
/// the operator typed. These tests pin that honesty down.
void main() {
  const unconfirmed = RuleParameters();
  const confirmed = RuleParameters(
    ewayBillDigits: 12,
    ewayDigitsConfirmed: true,
  );

  test('nothing is reported until the operator confirms the length', () {
    final check = checkEwayShape('123456789012', unconfirmed);
    expect(check.shape, EwayShape.notChecked);
    expect(check.isProblem, isFalse);
    expect(check.message, contains('Settings'));
    expect(check.message, contains('check the current rules'));
  });

  test('the default length is not treated as confirmed', () {
    expect(unconfirmed.ewayBillDigits, 12);
    expect(unconfirmed.ewayDigitsConfirmed, isFalse);
  });

  test('no number recorded is not a failure', () {
    final check = checkEwayShape('', confirmed);
    expect(check.shape, EwayShape.notRecorded);
    expect(check.isProblem, isFalse);
    expect(check.message, contains('No e-way bill number recorded'));
  });

  test('a number of the expected length still says it was not verified', () {
    final check = checkEwayShape('1234 5678 9012', confirmed);
    expect(check.shape, EwayShape.matchesExpectedShape);
    expect(check.isProblem, isFalse);
    expect(check.message, contains('12 digits'));
    expect(
      check.message,
      contains('does not check this number with the e-way bill portal'),
    );
  });

  test('a wrong length names the two numbers it compared', () {
    final check = checkEwayShape('12345', confirmed);
    expect(check.shape, EwayShape.wrongShape);
    expect(check.isProblem, isTrue);
    expect(check.message, contains('has 5 digits'));
    expect(check.message, contains('expected 12 digits'));
  });

  test('letters in the number are a wrong shape, not a pass', () {
    final check = checkEwayShape('12345678901X', confirmed);
    expect(check.shape, EwayShape.wrongShape);
    expect(check.message, contains('not digits'));
  });

  test('the operator can set their own length', () {
    const sixteen = RuleParameters(
      ewayBillDigits: 16,
      ewayDigitsConfirmed: true,
    );
    expect(
      checkEwayShape('1234567890123456', sixteen).shape,
      EwayShape.matchesExpectedShape,
    );
    expect(checkEwayShape('123456789012', sixteen).shape, EwayShape.wrongShape);
  });

  test('parameters survive storage, and a bad stored value falls back', () {
    final back = RuleParameters.fromJson(confirmed.toJson());
    expect(back.ewayBillDigits, 12);
    expect(back.ewayDigitsConfirmed, isTrue);

    final bad = RuleParameters.fromJson(<String, Object?>{
      'ewayBillDigits': 0,
      'ewayDigitsConfirmed': 'yes',
    });
    expect(bad.ewayBillDigits, RuleParameters.defaultEwayBillDigits);
    expect(
      bad.ewayDigitsConfirmed,
      isFalse,
      reason: 'only a real true counts as confirmed',
    );
  });

  test('the rule is cited by name and carries no invented figures', () {
    expect(ewayBillRuleCitation, contains('Rule 138'));
    expect(ewayBillRuleCitation, contains('2017'));
    // No threshold, validity period or form number is stated anywhere.
    for (final text in <String>[
      ewayBillRuleCitation,
      ewayBillNotVerifiedNotice,
      ewayDigitsUnconfirmedNotice,
    ]) {
      expect(text.toLowerCase(), isNot(contains('50,000')));
      expect(text.toLowerCase(), isNot(contains('ewb-01')));
      expect(text.toLowerCase(), isNot(contains('valid for')));
    }
  });
}
