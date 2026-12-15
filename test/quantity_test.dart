import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/domain/quantity.dart';

/// Quantities are integers in thousandths of a unit, and units are never
/// converted. Both of those are load-bearing: a register that rounds is not
/// evidence, and an app that silently turns bags into kilograms invents a
/// number nobody counted.
void main() {
  group('reading a quantity off a challan', () {
    test('whole numbers, decimals and grouped digits', () {
      expect(parseQtyMilli('200'), 200000);
      expect(parseQtyMilli('2.5'), 2500);
      expect(parseQtyMilli('2.500'), 2500);
      expect(parseQtyMilli('0.125'), 125);
      expect(parseQtyMilli('1,200'), 1200000);
      expect(parseQtyMilli(' 40 '), 40000);
      expect(parseQtyMilli('0'), 0);
    });

    test('a fourth decimal place is refused, never rounded', () {
      expect(parseQtyMilli('2.5005'), isNull);
      expect(parseQtyMilli('0.0001'), isNull);
    });

    test(
      'a negative quantity is refused: direction lives in the entry kind',
      () {
        expect(parseQtyMilli('-5'), isNull);
      },
    );

    test('nonsense is refused rather than read as zero', () {
      expect(parseQtyMilli(''), isNull);
      expect(parseQtyMilli('about 200'), isNull);
      expect(parseQtyMilli('2.5.0'), isNull);
      expect(parseQtyMilli('200 bags'), isNull);
    });

    test('an absurd quantity is refused', () {
      expect(parseQtyMilli('1000001'), isNull);
      expect(parseQtyMilli('99999999999999999999'), isNull);
    });
  });

  group('writing a quantity back', () {
    test('round trips through the parser unchanged', () {
      for (final raw in <String>['200', '2.5', '0.125', '1', '0']) {
        final milli = parseQtyMilli(raw)!;
        expect(parseQtyMilli(formatQtyDigits(milli)), milli, reason: raw);
      }
    });

    test('trailing zeros are dropped but nothing is rounded', () {
      expect(formatQtyDigits(2500), '2.5');
      expect(formatQtyDigits(2050), '2.05');
      expect(formatQtyDigits(2005), '2.005');
      expect(formatQtyDigits(200000), '200');
    });

    test('the unit is always shown next to the number', () {
      expect(formatQty(200000, QtyUnit.bag), '200 bag');
      expect(formatQty(2500, QtyUnit.mt), '2.5 MT');
      expect(formatQty(0, QtyUnit.cum), '0 cum');
    });
  });

  group('units', () {
    test('an unknown unit code is never guessed', () {
      expect(QtyUnit.fromCode('bag'), QtyUnit.bag);
      expect(QtyUnit.fromCode('MT'), QtyUnit.mt);
      expect(QtyUnit.fromCode('mt'), isNull);
      expect(QtyUnit.fromCode('tonnes'), isNull);
      expect(QtyUnit.fromCode(null), isNull);
    });

    test('comparing across units throws instead of converting', () {
      const bags = Qty(200000, QtyUnit.bag);
      const kilos = Qty(200000, QtyUnit.kg);
      expect(bags.compareTo(const Qty(100000, QtyUnit.bag)), greaterThan(0));
      expect(() => bags.compareTo(kilos), throwsArgumentError);
    });

    test('a quantity carries its unit into equality', () {
      expect(const Qty(1000, QtyUnit.bag), const Qty(1000, QtyUnit.bag));
      expect(
        const Qty(1000, QtyUnit.bag) == const Qty(1000, QtyUnit.kg),
        isFalse,
      );
    });
  });

  test('a long run of receipts adds up exactly', () {
    // The reason the quantities are integers: 1000 deliveries of 0.001 MT is
    // exactly 1 MT, which is not true of binary floating point.
    var total = 0;
    for (var i = 0; i < 1000; i++) {
      total += parseQtyMilli('0.001')!;
    }
    expect(total, 1000);
    expect(formatQty(total, QtyUnit.mt), '1 MT');
  });
}
