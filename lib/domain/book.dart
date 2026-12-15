/// One site's book: its purchase orders, its gate register and its parameters.
///
/// Immutable. Every change returns a new [Book], which keeps the sums in
/// `reconcile.dart` pure and makes storing a change a single assignment.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'purchase_order.dart';
import 'quantity.dart';
import 'reconcile.dart';
import 'register.dart';
import 'rules.dart';

class Book {
  const Book({
    this.siteName = '',
    this.orders = const <PurchaseOrder>[],
    this.register = const <RegisterEntry>[],
    this.rules = const RuleParameters(),
  });

  static const Book empty = Book();

  /// Shown on exports so a printed register says which site it is from.
  final String siteName;

  final List<PurchaseOrder> orders;

  /// The register, in register order. Append-only: the only operation that
  /// adds to it is [withEntry], and nothing removes from it.
  final List<RegisterEntry> register;

  final RuleParameters rules;

  // ---------------------------------------------------------------- queries

  List<PoLine> get poLines => <PoLine>[for (final o in orders) ...o.lines];

  PurchaseOrder? orderByNumber(String number) {
    for (final o in orders) {
      if (o.number == number) return o;
    }
    return null;
  }

  PoLine? poLineById(String id) {
    for (final o in orders) {
      for (final l in o.lines) {
        if (l.id == id) return l;
      }
    }
    return null;
  }

  RegisterEntry? entryById(String id) {
    for (final e in register) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// The supplier the order was placed on, or `''` when the order is unknown.
  String supplierOfPo(String poNumber) =>
      orderByNumber(poNumber)?.supplier ?? '';

  /// Everything the screens need, worked out from the register.
  SiteReview review() => reviewSite(
    poLines: poLines,
    log: register,
    rules: rules,
    supplierOfPo: supplierOfPo,
  );

  /// Why this proposed gate receipt cannot be written, or `null` when it can.
  ///
  /// **One place.** The form calls it to explain the refusal before the
  /// operator presses save, and the store calls it again before appending, so
  /// nothing reaches the register by a path that skipped a check.
  String? problemWithReceipt({
    required String material,
    required QtyUnit unit,
    required int receivedMilli,
    required int acceptedMilli,
    required int rejectedMilli,
    required String challanNo,
    required String? poNumber,
    required String? poLineId,
    DateTime? eventDate,
    DateTime? now,
  }) {
    final movement = validateMovement(
      kind: RegisterEntryKind.gateReceipt,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      issuedMilli: 0,
      challanNo: challanNo,
      material: material,
      poNumber: poNumber,
      poLineId: poLineId,
    );
    if (movement != null) return movement;

    if (poLineId != null) {
      final line = poLineById(poLineId);
      if (line == null) {
        return 'That order line is not in this book. Add the purchase order '
            'first, or record the delivery with no PO linked - it will be held '
            'out of site stock until a correction links it.';
      }
      if (line.poNumber != poNumber) {
        return 'Order line ${line.id} belongs to PO ${line.poNumber}, not '
            '$poNumber.';
      }
      if (line.unit != unit) {
        return 'The challan is counted in ${unit.code} and PO ${line.poNumber} '
            'orders in ${line.unit.code}. This tool never converts between '
            'units: record the challan in ${line.unit.code}, or raise an '
            'amended order.';
      }
    }

    if (eventDate != null) {
      final limit = now ?? DateTime.now();
      if (eventDate.isAfter(limit)) {
        return 'The challan date is in the future. Write the date printed on '
            'the challan.';
      }
    }
    return null;
  }

  // --------------------------------------------------------------- mutation

  /// Adds an order. Replacing an existing number is refused by the caller;
  /// orders have no edit path.
  Book withOrder(PurchaseOrder order) => copyWith(
    orders: <PurchaseOrder>[
      ...orders.where((o) => o.number != order.number),
      order,
    ],
  );

  /// **The only way into the register.** Appends; never replaces.
  Book withEntry(RegisterEntry entry) =>
      copyWith(register: <RegisterEntry>[...register, entry]);

  Book copyWith({
    String? siteName,
    List<PurchaseOrder>? orders,
    List<RegisterEntry>? register,
    RuleParameters? rules,
  }) => Book(
    siteName: siteName ?? this.siteName,
    orders: orders ?? this.orders,
    register: register ?? this.register,
    rules: rules ?? this.rules,
  );

  // ---------------------------------------------------------------- storage

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    if (siteName.isNotEmpty) 'siteName': siteName,
    'rules': rules.toJson(),
    'orders': orders.map((o) => o.toJson()).toList(),
    'register': register.map((e) => e.toJson()).toList(),
  };

  /// Reads a book back.
  ///
  /// An unreadable **order** line is skipped - an order is a convenience copy
  /// and a missing line shows up as an unlinked receipt. An unreadable
  /// **register** row throws [FormatException]: the register is the evidence,
  /// and a register that quietly opens one row short is worse than one that
  /// refuses to open.
  static Book fromJson(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('stored book is not a record');
    }
    final orders = <PurchaseOrder>[];
    final rawOrders = raw['orders'];
    if (rawOrders is List) {
      for (final item in rawOrders) {
        final o = PurchaseOrder.fromJson(item);
        if (o != null && orders.every((x) => x.number != o.number)) {
          orders.add(o);
        }
      }
    }
    final register = <RegisterEntry>[];
    final rawRegister = raw['register'];
    if (rawRegister is List) {
      for (final item in rawRegister) {
        register.add(RegisterEntry.fromJson(item));
      }
    }
    final siteName = raw['siteName'];
    return Book(
      siteName: siteName is String ? siteName : '',
      orders: orders,
      register: register,
      rules: RuleParameters.fromJson(raw['rules']),
    );
  }
}
