/// Quantities for the gate register.
///
/// Every quantity in this app is a whole number of **thousandths of its unit**
/// held in an `int` - 200 bags is `200000` milli-bag, 2.5 tonnes is `2500`
/// milli-tonne. Integers are used instead of `double` so that replaying a
/// year of receipts and issues can never drift by a fraction of a bag, and so
/// that a quantity an engineer disputes is the same number every time it is
/// added up.
///
/// A unit is part of the quantity and is **never converted**. The app does not
/// know how many kilograms are in a bag of cement, how many bags are in a
/// tonne, or what a cubic metre of sand weighs - those depend on the material,
/// the supplier and the site. A challan written in one unit against a purchase
/// order written in another is refused, not converted.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// Thousandths of a unit in one unit.
const int milliPerUnit = 1000;

/// The units a site storekeeper actually writes on a challan.
///
/// Codes are stored in the register and in exports, so they must not change.
/// Adding a unit here is safe; renaming a code is not.
enum QtyUnit {
  bag('bag', 'bags'),
  kg('kg', 'kilograms'),
  mt('MT', 'metric tonnes'),
  cum('cum', 'cubic metres'),
  sqm('sqm', 'square metres'),
  m('m', 'metres'),
  nos('nos', 'number (pieces)'),
  ltr('ltr', 'litres');

  const QtyUnit(this.code, this.label);

  /// Short form, as written on the challan, e.g. `bag`. Stored verbatim.
  final String code;

  /// Spelled out for a settings list, e.g. `bags`.
  final String label;

  /// Reads a stored unit code. Returns `null` for anything unknown rather
  /// than guessing a unit - a register row whose unit cannot be read is a
  /// failure and has to surface as one.
  static QtyUnit? fromCode(String? code) {
    for (final u in QtyUnit.values) {
      if (u.code == code) return u;
    }
    return null;
  }
}

/// The largest quantity one register row may hold: one million units.
///
/// Anything larger is a slipped finger, not a lorry load, and the cap keeps a
/// long digit run from overflowing when it is multiplied up to thousandths.
const int maxQtyMilli = 1000 * 1000 * milliPerUnit;

/// Reads a quantity as written on a challan and returns thousandths of the
/// unit, or `null` when it is not a quantity.
///
/// Accepts `200`, `200.5`, `2.500`, `0.125`, `1,200`. **Rejects** more than
/// three decimal places rather than rounding them away: the register is
/// evidence, so a quantity it cannot hold exactly is refused at the keyboard
/// instead of being quietly changed. Negative quantities are refused too - the
/// direction of a movement is carried by the kind of entry, never by a sign.
int? parseQtyMilli(String raw) {
  final s = raw.trim().replaceAll(',', '');
  if (s.isEmpty) return null;
  final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(s);
  if (match == null) return null;
  final whole = int.tryParse(match.group(1)!);
  if (whole == null || whole > maxQtyMilli ~/ milliPerUnit) return null;
  final fracText = match.group(2);
  final frac = fracText == null ? 0 : int.parse(fracText.padRight(3, '0'));
  return whole * milliPerUnit + frac;
}

/// Writes [milli] back as digits, with no unit: `200`, `200.5`, `0.125`.
///
/// Trailing zeros in the fraction are dropped because a storekeeper reads
/// `200`, not `200.000`; nothing is rounded, so the string always reads back
/// through [parseQtyMilli] as the same integer.
String formatQtyDigits(int milli) {
  final negative = milli < 0;
  final abs = negative ? -milli : milli;
  final whole = abs ~/ milliPerUnit;
  final frac = abs % milliPerUnit;
  final sign = negative ? '-' : '';
  if (frac == 0) return '$sign$whole';
  final fracText = frac
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$sign$whole.$fracText';
}

/// Writes [milli] with its unit, e.g. `200 bag`. The unit is always shown:
/// a bare number in a materials register is how a short supply hides.
String formatQty(int milli, QtyUnit unit) =>
    '${formatQtyDigits(milli)} ${unit.code}';

/// A quantity and the unit it was counted in, kept together so the two can
/// never be separated by accident.
class Qty implements Comparable<Qty> {
  const Qty(this.milli, this.unit);

  /// Thousandths of [unit].
  final int milli;
  final QtyUnit unit;

  bool get isZero => milli == 0;

  @override
  String toString() => formatQty(milli, unit);

  /// Only quantities in the same unit can be compared. Comparing across units
  /// throws rather than returning a plausible-looking answer.
  @override
  int compareTo(Qty other) {
    if (other.unit != unit) {
      throw ArgumentError(
        'cannot compare ${unit.code} with ${other.unit.code}: '
        'this tool never converts between units',
      );
    }
    return milli.compareTo(other.milli);
  }

  @override
  bool operator ==(Object other) =>
      other is Qty && other.milli == milli && other.unit == unit;

  @override
  int get hashCode => Object.hash(milli, unit);
}
