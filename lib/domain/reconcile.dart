/// The reconciliation: ordered against received against accepted.
///
/// Three quantities, never one. **Ordered** is what the office asked for.
/// **Received** is what was counted off the lorry. **Accepted** is what was
/// taken into stock after the gate refused what it refused. Short supply is
/// received against ordered; over-billing shows up as accepted against ordered
/// after a rejection; a full reject is received with nothing accepted. Every
/// flag below names the two quantities it compared, because a storekeeper
/// arguing with a supplier needs the numbers, not a red dot.
///
/// Site stock is derived here by replaying the register. It is never stored.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'purchase_order.dart';
import 'quantity.dart';
import 'register.dart';
import 'rules.dart';

/// The headline state of one purchase-order line.
enum DeliveryStatus {
  /// **No challan has been recorded against this line.** This is NOT the same
  /// as nothing having been delivered: the gate may simply not have written it
  /// up yet. The app refuses to report a quantity for this line at all.
  noChallanRecorded,

  /// A challan is recorded and it says nothing arrived - an empty vehicle, or
  /// a delivery cancelled at the gate. An asserted zero, not a missing record.
  nothingDelivered,

  /// Material arrived and all of it was refused. Stock did not move.
  fullyRejected,

  /// Less was received than was ordered.
  shortSupplied,

  /// More was received than the order covers.
  overSupplied,

  /// The full ordered quantity arrived, but part of it was refused, so less
  /// than the order went into stock.
  shortAfterRejection,

  /// Received and accepted both equal the ordered quantity.
  complete,

  /// A receipt against this line is counted in a different unit from the
  /// order. Nothing is reconciled and nothing is converted.
  unitMismatch;

  /// Short ASCII headline for the UI.
  String get headline => switch (this) {
    DeliveryStatus.noChallanRecorded => 'No challan recorded',
    DeliveryStatus.nothingDelivered => 'Recorded: nothing delivered',
    DeliveryStatus.fullyRejected => 'Fully rejected',
    DeliveryStatus.shortSupplied => 'Short supply',
    DeliveryStatus.overSupplied => 'Over-supply',
    DeliveryStatus.shortAfterRejection => 'Short after rejection',
    DeliveryStatus.complete => 'Complete',
    DeliveryStatus.unitMismatch => 'Unit mismatch',
  };

  /// Whether this state needs somebody to do something.
  bool get needsAttention =>
      this != DeliveryStatus.complete &&
      this != DeliveryStatus.noChallanRecorded;
}

/// One comparison that did not come out level, with the numbers in it.
class MismatchFlag {
  const MismatchFlag(this.code, this.message);

  /// Stable code, for tests and exports.
  final String code;

  /// Reads as a sentence and always names both quantities compared.
  final String message;
}

/// Why a recorded receipt is not counted into site stock.
enum UnlinkedReason {
  /// The operator recorded the delivery without linking an order.
  noPoLinked,

  /// A link was recorded but the order line is not in this book.
  poLineNotFound,
}

/// A receipt that is in the register but not in the stock.
///
/// Goods that arrived are always recorded - refusing to record them would
/// lose the evidence. They are held here, visibly, until a correction links
/// them to an order line. They are never silently added to stock.
class UnlinkedReceipt {
  const UnlinkedReceipt(this.entry, this.reason);

  final RegisterEntry entry;
  final UnlinkedReason reason;

  String get message => switch (reason) {
    UnlinkedReason.noPoLinked =>
      'Challan ${entry.challanNo}: no PO linked. '
          '${formatQty(entry.acceptedMilli, entry.unit)} of '
          '${entry.material} is recorded as accepted at the gate but is NOT '
          'in site stock. Correct the entry to link an order line.',
    UnlinkedReason.poLineNotFound =>
      'Challan ${entry.challanNo}: order line "${entry.poLineId}" on PO '
          '${entry.poNumber} is not in this book. '
          '${formatQty(entry.acceptedMilli, entry.unit)} of '
          '${entry.material} is NOT in site stock. Add the order, then correct '
          'the entry.',
  };
}

/// What the register says is standing on the site, for one material in one
/// unit. Derived, never stored.
class StockLine {
  const StockLine({
    required this.material,
    required this.unit,
    required this.acceptedMilli,
    required this.issuedMilli,
  });

  /// The material as first written, for display. Grouping is by
  /// [materialKeyOf].
  final String material;
  final QtyUnit unit;

  /// Everything accepted into stock, replayed from the register.
  final int acceptedMilli;

  /// Everything issued out, replayed from the register.
  final int issuedMilli;

  int get onHandMilli => acceptedMilli - issuedMilli;

  /// More issued than ever accepted. The register is wrong somewhere, or
  /// material moved without being written up - either way it must shout.
  bool get isNegative => onHandMilli < 0;

  String get onHandLabel => formatQty(onHandMilli, unit);
}

/// One purchase-order line with everything the register says about it.
class PoLineReconciliation {
  const PoLineReconciliation({
    required this.line,
    required this.receipts,
    required this.status,
    required this.flags,
    required this.receivedMilli,
    required this.acceptedMilli,
    required this.rejectedMilli,
  });

  final PoLine line;

  /// Effective receipts against this line, in register order. More than one
  /// means more than one delivery against the same line, which is normal.
  final List<RegisterEntry> receipts;

  final DeliveryStatus status;
  final List<MismatchFlag> flags;

  /// **`null` when no challan has been recorded against this line.** Not zero:
  /// the app does not know what arrived, and says so. Zero means a challan was
  /// recorded saying nothing arrived.
  final int? receivedMilli;
  final int? acceptedMilli;
  final int? rejectedMilli;

  int get receiptCount => receipts.length;

  bool get hasChallanRecorded => receivedMilli != null;

  /// Ordered less accepted, when that can be worked out at all. Positive means
  /// the site is still waiting for that much.
  int? get pendingMilli =>
      acceptedMilli == null ? null : line.orderedMilli - acceptedMilli!;

  /// What to print where a quantity would go, so a missing challan can never
  /// be read as a zero.
  String label(int? milli) =>
      milli == null ? 'not recorded' : formatQty(milli, line.unit);
}

/// Everything the home screen and the exports need, worked out in one pass.
class SiteReview {
  const SiteReview({
    required this.lines,
    required this.unlinked,
    required this.stock,
    required this.chain,
    required this.ewayProblems,
    required this.ewayNotChecked,
  });

  final List<PoLineReconciliation> lines;

  /// Receipts recorded but held out of stock. Shown loudly; never hidden.
  final List<UnlinkedReceipt> unlinked;

  final List<StockLine> stock;
  final ChainCheck chain;

  /// Receipts whose e-way bill number does not have the expected shape.
  final int ewayProblems;

  /// Receipts carrying an e-way bill number whose shape was not checked
  /// because the expected length is not confirmed in Settings.
  final int ewayNotChecked;

  List<PoLineReconciliation> get linesNeedingAttention =>
      lines.where((l) => l.status.needsAttention).toList();

  List<PoLineReconciliation> get linesAwaitingChallan =>
      lines.where((l) => l.status == DeliveryStatus.noChallanRecorded).toList();

  List<StockLine> get negativeStock =>
      stock.where((s) => s.isNegative).toList();
}

/// Reconciles one order line against the receipts recorded for it.
///
/// [receipts] must already be the effective (not superseded) receipts whose
/// `poLineId` is this line's id, in register order.
PoLineReconciliation reconcilePoLine(
  PoLine line,
  List<RegisterEntry> receipts,
) {
  final flags = <MismatchFlag>[];

  final wrongUnit = receipts.where((r) => r.unit != line.unit).toList();
  if (wrongUnit.isNotEmpty) {
    for (final r in wrongUnit) {
      flags.add(
        MismatchFlag(
          'unitMismatch',
          'Challan ${r.challanNo} is counted in ${r.unit.code} '
              '(${formatQty(r.receivedMilli, r.unit)}) while PO '
              '${line.poNumber} orders in ${line.unit.code} '
              '(${formatQty(line.orderedMilli, line.unit)}). This tool does '
              'not convert between units - record the challan in the unit the '
              'order uses, or raise an amended order.',
        ),
      );
    }
    return PoLineReconciliation(
      line: line,
      receipts: receipts,
      status: DeliveryStatus.unitMismatch,
      flags: flags,
      receivedMilli: null,
      acceptedMilli: null,
      rejectedMilli: null,
    );
  }

  if (receipts.isEmpty) {
    return PoLineReconciliation(
      line: line,
      receipts: receipts,
      status: DeliveryStatus.noChallanRecorded,
      flags: const <MismatchFlag>[],
      receivedMilli: null,
      acceptedMilli: null,
      rejectedMilli: null,
    );
  }

  var received = 0;
  var accepted = 0;
  var rejected = 0;
  for (final r in receipts) {
    received += r.receivedMilli;
    accepted += r.acceptedMilli;
    rejected += r.rejectedMilli;
  }

  final ordered = line.orderedMilli;
  final unit = line.unit;
  String q(int milli) => formatQty(milli, unit);

  if (received < ordered) {
    flags.add(
      MismatchFlag(
        'shortSupply',
        'Short supply: received ${q(received)} against ordered ${q(ordered)} '
            '- short by ${q(ordered - received)}.',
      ),
    );
  }
  if (received > ordered) {
    flags.add(
      MismatchFlag(
        'overSupply',
        'Over-supply: received ${q(received)} against ordered ${q(ordered)} '
            '- ${q(received - ordered)} more than this order line covers. '
            'Anything above the ordered quantity has no rate on this line; '
            'check the bill before it is passed.',
      ),
    );
  }
  if (rejected > 0 && accepted > 0) {
    flags.add(
      MismatchFlag(
        'partialReject',
        'Partial reject: rejected ${q(rejected)} of ${q(received)} received '
            '- ${q(accepted)} accepted into stock.',
      ),
    );
  }
  if (received > 0 && accepted == 0) {
    flags.add(
      MismatchFlag(
        'fullReject',
        'Full reject: all ${q(received)} received was refused and went back '
            'with the vehicle. Site stock did not move.',
      ),
    );
  }
  if (accepted < ordered && received >= ordered) {
    flags.add(
      MismatchFlag(
        'shortAfterReject',
        'Accepted ${q(accepted)} against ordered ${q(ordered)} after '
            'rejecting ${q(rejected)} - ${q(ordered - accepted)} of the order '
            'is still outstanding even though the full quantity arrived.',
      ),
    );
  }

  final DeliveryStatus status;
  if (received == 0) {
    status = DeliveryStatus.nothingDelivered;
  } else if (accepted == 0) {
    status = DeliveryStatus.fullyRejected;
  } else if (received > ordered) {
    status = DeliveryStatus.overSupplied;
  } else if (received < ordered) {
    status = DeliveryStatus.shortSupplied;
  } else if (accepted < ordered) {
    status = DeliveryStatus.shortAfterRejection;
  } else {
    status = DeliveryStatus.complete;
  }

  return PoLineReconciliation(
    line: line,
    receipts: receipts,
    status: status,
    flags: flags,
    receivedMilli: received,
    acceptedMilli: accepted,
    rejectedMilli: rejected,
  );
}

/// Replays [log] into site stock, one line per material and unit.
///
/// Only accepted quantities on receipts **with a resolvable order line** count
/// in; issues always count out. Receipts with no order link are reported by
/// [reviewSite] instead, and deliberately left out of stock.
List<StockLine> siteStock(List<RegisterEntry> log, Set<String> knownPoLineIds) {
  final names = <String, String>{};
  final accepted = <String, int>{};
  final issued = <String, int>{};
  final units = <String, QtyUnit>{};

  for (final e in log) {
    final key = '${materialKeyOf(e.material)}|${e.unit.code}';
    names.putIfAbsent(key, () => e.material.trim());
    units.putIfAbsent(key, () => e.unit);
    if (e.isReceipt) {
      if (!e.hasPoLink || !knownPoLineIds.contains(e.poLineId)) continue;
      accepted[key] = (accepted[key] ?? 0) + e.acceptedMilli;
    } else {
      issued[key] = (issued[key] ?? 0) + e.issuedMilli;
    }
  }

  final keys = <String>{...accepted.keys, ...issued.keys}.toList()..sort();
  return <StockLine>[
    for (final key in keys)
      StockLine(
        material: names[key] ?? key,
        unit: units[key]!,
        acceptedMilli: accepted[key] ?? 0,
        issuedMilli: issued[key] ?? 0,
      ),
  ];
}

/// Works out everything about one site's book in a single pass.
///
/// [log] is the whole register, in register order; superseded rows are dropped
/// here, not by the caller.
SiteReview reviewSite({
  required List<PoLine> poLines,
  required List<RegisterEntry> log,
  required RuleParameters rules,
  String Function(String poNumber)? supplierOfPo,
}) {
  final effective = effectiveEntries(log);
  final knownIds = poLines.map((l) => l.id).toSet();

  final byLine = <String, List<RegisterEntry>>{};
  final unlinked = <UnlinkedReceipt>[];
  var ewayProblems = 0;
  var ewayNotChecked = 0;

  for (final e in effective) {
    if (e.ewayBillNo.trim().isNotEmpty) {
      final shape = checkEwayShape(e.ewayBillNo, rules);
      if (shape.isProblem) ewayProblems++;
      if (shape.shape == EwayShape.notChecked) ewayNotChecked++;
    }
    if (!e.isReceipt) continue;
    if (!e.hasPoLink) {
      unlinked.add(UnlinkedReceipt(e, UnlinkedReason.noPoLinked));
      continue;
    }
    if (!knownIds.contains(e.poLineId)) {
      unlinked.add(UnlinkedReceipt(e, UnlinkedReason.poLineNotFound));
      continue;
    }
    byLine.putIfAbsent(e.poLineId!, () => <RegisterEntry>[]).add(e);
  }

  final lines = <PoLineReconciliation>[];
  for (final line in poLines) {
    final receipts = byLine[line.id] ?? const <RegisterEntry>[];
    final reco = reconcilePoLine(line, receipts);
    final supplierFlags = <MismatchFlag>[];
    final orderSupplier = supplierOfPo?.call(line.poNumber) ?? '';
    for (final r in receipts) {
      if (orderSupplier.trim().isEmpty || r.supplier.trim().isEmpty) continue;
      if (r.supplier.trim().toLowerCase() !=
          orderSupplier.trim().toLowerCase()) {
        supplierFlags.add(
          MismatchFlag(
            'supplierMismatch',
            'Challan ${r.challanNo} names supplier "${r.supplier}" while PO '
                '${line.poNumber} is placed on "$orderSupplier".',
          ),
        );
      }
    }
    lines.add(
      supplierFlags.isEmpty
          ? reco
          : PoLineReconciliation(
              line: reco.line,
              receipts: reco.receipts,
              status: reco.status,
              flags: <MismatchFlag>[...reco.flags, ...supplierFlags],
              receivedMilli: reco.receivedMilli,
              acceptedMilli: reco.acceptedMilli,
              rejectedMilli: reco.rejectedMilli,
            ),
    );
  }

  return SiteReview(
    lines: lines,
    unlinked: unlinked,
    stock: siteStock(effective, knownIds),
    chain: verifyChain(log),
    ewayProblems: ewayProblems,
    ewayNotChecked: ewayNotChecked,
  );
}
