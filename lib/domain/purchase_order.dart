/// Purchase orders and their lines - the "ordered" side of the comparison.
///
/// A purchase order here is a copy of what the office issued, typed in by the
/// storekeeper so the gate has something to check a challan against. It is
/// **immutable once added**: there is no edit path and no delete path, because
/// the register below it is evidence and evidence that can be re-based on a
/// quietly changed order is not evidence. A corrected order is a new order
/// with its own number (or a new line), and the old one stays.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'quantity.dart';

/// One line of a purchase order: a material, a quantity, a unit.
class PoLine {
  const PoLine({
    required this.id,
    required this.poNumber,
    required this.material,
    required this.orderedMilli,
    required this.unit,
    this.rate = '',
  });

  /// Unique inside one site's book.
  final String id;

  /// The order this line belongs to, as the office wrote it.
  final String poNumber;

  /// The material as written on the order, e.g. `OPC 53 cement`.
  final String material;

  /// Ordered quantity in thousandths of [unit]. See `quantity.dart`.
  final int orderedMilli;

  /// The unit the order is written in. A challan in another unit is refused,
  /// never converted.
  final QtyUnit unit;

  /// The rate as printed on the order, kept verbatim as text and never used
  /// in any arithmetic. This tool checks quantities, not prices.
  final String rate;

  Qty get ordered => Qty(orderedMilli, unit);

  /// How the same material is recognised across orders and receipts: trimmed
  /// and case-folded. Two spellings are two materials, which is the honest
  /// answer - the app will not guess that `OPC 53` and `cement OPC53` are one.
  String get materialKey => materialKeyOf(material);

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'poNumber': poNumber,
    'material': material,
    'orderedMilli': orderedMilli,
    'unit': unit.code,
    if (rate.isNotEmpty) 'rate': rate,
  };

  /// Reads a line back, or `null` when the record is unusable - including an
  /// unreadable unit, which is never guessed.
  static PoLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final poNumber = raw['poNumber'];
    final material = raw['material'];
    final ordered = raw['orderedMilli'];
    final unit = QtyUnit.fromCode(raw['unit'] as String?);
    if (id is! String || id.isEmpty) return null;
    if (poNumber is! String || poNumber.isEmpty) return null;
    if (material is! String || material.trim().isEmpty) return null;
    if (ordered is! int || ordered < 0 || ordered > maxQtyMilli) return null;
    if (unit == null) return null;
    final rate = raw['rate'];
    return PoLine(
      id: id,
      poNumber: poNumber,
      material: material,
      orderedMilli: ordered,
      unit: unit,
      rate: rate is String ? rate : '',
    );
  }
}

/// A purchase order as typed in at the site.
class PurchaseOrder {
  const PurchaseOrder({
    required this.number,
    required this.supplier,
    this.orderDate,
    this.lines = const <PoLine>[],
  });

  /// As the office wrote it. Used as the key, so two orders cannot share one.
  final String number;
  final String supplier;

  /// The date printed on the order, as asserted by whoever typed it in. Not
  /// the date this record was created - see `RegisterEntry.recordedAt`.
  final DateTime? orderDate;

  final List<PoLine> lines;

  PurchaseOrder withLine(PoLine line) => PurchaseOrder(
    number: number,
    supplier: supplier,
    orderDate: orderDate,
    lines: <PoLine>[...lines, line],
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'number': number,
    'supplier': supplier,
    if (orderDate != null) 'orderDate': orderDate!.toIso8601String(),
    'lines': lines.map((l) => l.toJson()).toList(),
  };

  static PurchaseOrder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final number = raw['number'];
    final supplier = raw['supplier'];
    if (number is! String || number.trim().isEmpty) return null;
    if (supplier is! String) return null;
    final lines = <PoLine>[];
    final rawLines = raw['lines'];
    if (rawLines is List) {
      for (final item in rawLines) {
        final line = PoLine.fromJson(item);
        if (line != null && lines.every((l) => l.id != line.id)) {
          lines.add(line);
        }
      }
    }
    final date = raw['orderDate'];
    return PurchaseOrder(
      number: number,
      supplier: supplier,
      orderDate: date is String ? DateTime.tryParse(date) : null,
      lines: lines,
    );
  }
}

/// Case-folded, trimmed material name. Used to group stock.
String materialKeyOf(String material) =>
    material.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
