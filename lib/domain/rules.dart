/// **The one file that holds rule-derived parameters.**
///
/// There is exactly one of them: how many digits an Indian e-way bill number
/// is expected to have. It lives here, it is editable by the operator, and
/// until the operator confirms it against the current rules the app refuses to
/// report on the shape of any e-way bill number at all.
///
/// What this app does NOT hold, and will not invent: consignment-value
/// thresholds above which an e-way bill is required, validity periods, the
/// distance bands those periods depend on, form numbers, exemptions, and the
/// list of goods outside the scheme. None of those are stated anywhere in this
/// tool. Look them up on the e-way bill portal or ask your tax adviser.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// The rule that requires an e-way bill for a movement of goods in India.
///
/// Cited by name only. This tool states no threshold, no validity period and
/// no form number from it - see the library comment above.
const String ewayBillRuleCitation =
    'Rule 138, Central Goods and Services Tax Rules, 2017 (India)';

/// Said in the UI, in the README and on the explainer page, wherever an e-way
/// bill number is shown. It is the single most important sentence in this
/// tool, because a storekeeper who believes the number was checked will wave
/// the lorry through.
const String ewayBillNotVerifiedNotice =
    'This app does not check this number with the e-way bill portal or any '
    'other authority. It is recorded as entered. Verify it yourself.';

/// What the operator must do before the shape check will report anything.
const String ewayDigitsUnconfirmedNotice =
    'Expected length is not confirmed. Open Settings, check the current rules '
    'and confirm the expected number of digits.';

/// Rule-derived parameters, every one of them operator-editable.
class RuleParameters {
  const RuleParameters({
    this.ewayBillDigits = defaultEwayBillDigits,
    this.ewayDigitsConfirmed = false,
  });

  /// This tool's starting value, NOT a sourced figure. The operator confirms
  /// or changes it in Settings; until then no shape check runs.
  static const int defaultEwayBillDigits = 12;

  /// How many digits an e-way bill number is expected to have.
  final int ewayBillDigits;

  /// Set only when the operator has confirmed [ewayBillDigits] against the
  /// current rules. False means "nobody has checked this number yet".
  final bool ewayDigitsConfirmed;

  RuleParameters copyWith({int? ewayBillDigits, bool? ewayDigitsConfirmed}) =>
      RuleParameters(
        ewayBillDigits: ewayBillDigits ?? this.ewayBillDigits,
        ewayDigitsConfirmed: ewayDigitsConfirmed ?? this.ewayDigitsConfirmed,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'ewayBillDigits': ewayBillDigits,
    'ewayDigitsConfirmed': ewayDigitsConfirmed,
  };

  static RuleParameters fromJson(Object? raw) {
    if (raw is! Map) return const RuleParameters();
    final digits = raw['ewayBillDigits'];
    final confirmed = raw['ewayDigitsConfirmed'];
    return RuleParameters(
      ewayBillDigits: digits is int && digits > 0 && digits <= 40
          ? digits
          : defaultEwayBillDigits,
      ewayDigitsConfirmed: confirmed == true,
    );
  }
}

/// How an e-way bill number read, locally, against the operator's parameter.
enum EwayShape {
  /// No number was recorded on this receipt. Not an error: not every movement
  /// carries one, and this app does not know which ones must.
  notRecorded,

  /// A number is recorded but the expected length has not been confirmed, so
  /// the app will not say anything about its shape.
  notChecked,

  /// The recorded number has the expected number of digits.
  matchesExpectedShape,

  /// The recorded number does not have the expected shape.
  wrongShape,
}

/// The result of looking at an e-way bill number locally. Never a verdict on
/// whether the bill exists, is valid, or covers this consignment.
class EwayShapeCheck {
  const EwayShapeCheck(this.shape, this.message);

  final EwayShape shape;

  /// Names exactly what was compared with what, so the storekeeper can see the
  /// arithmetic rather than trust a tick.
  final String message;

  /// True only when the app actively found something wrong with the shape.
  bool get isProblem => shape == EwayShape.wrongShape;
}

/// Checks the **shape** of [number] against [rules], locally and only locally.
///
/// This is string arithmetic on the operator's own parameter. It cannot tell
/// whether the bill was ever generated, whether it is still valid, or whether
/// it covers these goods - nothing in this app can, because nothing in this
/// app makes a network call.
EwayShapeCheck checkEwayShape(String number, RuleParameters rules) {
  final digitsOnly = number.replaceAll(RegExp(r'[\s-]'), '');
  if (digitsOnly.isEmpty) {
    return const EwayShapeCheck(
      EwayShape.notRecorded,
      'No e-way bill number recorded on this receipt.',
    );
  }
  if (!rules.ewayDigitsConfirmed) {
    return const EwayShapeCheck(
      EwayShape.notChecked,
      'Shape not checked. $ewayDigitsUnconfirmedNotice',
    );
  }
  final expected = rules.ewayBillDigits;
  final allDigits = RegExp(r'^\d+$').hasMatch(digitsOnly);
  if (!allDigits) {
    return EwayShapeCheck(
      EwayShape.wrongShape,
      'Recorded number contains characters that are not digits; expected '
      '$expected digits. $ewayBillNotVerifiedNotice',
    );
  }
  if (digitsOnly.length != expected) {
    return EwayShapeCheck(
      EwayShape.wrongShape,
      'Recorded number has ${digitsOnly.length} digits; expected $expected '
      'digits. $ewayBillNotVerifiedNotice',
    );
  }
  return EwayShapeCheck(
    EwayShape.matchesExpectedShape,
    'Recorded number has $expected digits, the expected length. '
    '$ewayBillNotVerifiedNotice',
  );
}
