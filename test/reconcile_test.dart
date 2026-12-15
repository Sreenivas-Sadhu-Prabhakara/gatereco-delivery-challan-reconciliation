import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/domain/book.dart';
import 'package:gatereco/domain/purchase_order.dart';
import 'package:gatereco/domain/quantity.dart';
import 'package:gatereco/domain/reconcile.dart';
import 'package:gatereco/domain/register.dart';
import 'package:gatereco/domain/rules.dart';

/// Ordered, received, accepted: three quantities. Conflating any two of them
/// is the bug this whole tool exists to prevent, so every case below is a
/// shape of that bug.
///
/// 200 bags of cement ordered, in thousandths of a bag.
const int ordered200 = 200 * milliPerUnit;

const PoLine cementLine = PoLine(
  id: 'l-1',
  poNumber: 'PO-1',
  material: 'OPC 53 cement',
  orderedMilli: ordered200,
  unit: QtyUnit.bag,
);

RegisterEntry receipt(
  List<RegisterEntry> log, {
  required String challanNo,
  required int received,
  int rejected = 0,
  String material = 'OPC 53 cement',
  QtyUnit unit = QtyUnit.bag,
  String? poNumber = 'PO-1',
  String? poLineId = 'l-1',
  String supplier = 'Shree Traders',
  String eway = '',
}) {
  final e = RegisterEntry.appendedTo(
    log,
    id: 'r-${log.length + 1}',
    kind: RegisterEntryKind.gateReceipt,
    recordedAt: DateTime.utc(2026, 12, 15, 9, 30),
    eventDate: DateTime.utc(2026, 12, 15),
    material: material,
    unit: unit,
    receivedMilli: received,
    acceptedMilli: received - rejected,
    rejectedMilli: rejected,
    challanNo: challanNo,
    supplier: supplier,
    poNumber: poNumber,
    poLineId: poLineId,
    ewayBillNo: eway,
  );
  log.add(e);
  return e;
}

RegisterEntry issue(
  List<RegisterEntry> log, {
  required int issued,
  String material = 'OPC 53 cement',
  QtyUnit unit = QtyUnit.bag,
}) {
  final e = RegisterEntry.appendedTo(
    log,
    id: 'i-${log.length + 1}',
    kind: RegisterEntryKind.materialIssue,
    recordedAt: DateTime.utc(2026, 12, 15, 17, 0),
    material: material,
    unit: unit,
    issuedMilli: issued,
  );
  log.add(e);
  return e;
}

List<String> codes(PoLineReconciliation r) =>
    r.flags.map((f) => f.code).toList();

String messages(PoLineReconciliation r) =>
    r.flags.map((f) => f.message).join(' ');

void main() {
  group('a missing challan is not a zero delivery', () {
    test('no challan recorded reports no quantity at all', () {
      final r = reconcilePoLine(cementLine, const <RegisterEntry>[]);
      expect(r.status, DeliveryStatus.noChallanRecorded);
      expect(r.receivedMilli, isNull);
      expect(r.acceptedMilli, isNull);
      expect(r.rejectedMilli, isNull);
      expect(r.pendingMilli, isNull);
      expect(r.hasChallanRecorded, isFalse);
      expect(r.label(r.receivedMilli), 'not recorded');
      expect(r.flags, isEmpty, reason: 'nothing is wrong yet, only unknown');
      expect(
        r.status.needsAttention,
        isFalse,
        reason: 'a line nobody has written up is not a mismatch',
      );
    });

    test('a challan recorded saying nothing arrived is a different claim', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 0);
      final r = reconcilePoLine(cementLine, log);

      expect(r.status, DeliveryStatus.nothingDelivered);
      expect(r.receivedMilli, 0, reason: 'asserted zero, not unknown');
      expect(r.hasChallanRecorded, isTrue);
      expect(r.label(r.receivedMilli), '0 bag');
      expect(codes(r), contains('shortSupply'));
      expect(r.status.needsAttention, isTrue);
    });
  });

  group('short supply', () {
    test('180 received against 200 ordered names both quantities', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 180 * milliPerUnit);
      final r = reconcilePoLine(cementLine, log);

      expect(r.status, DeliveryStatus.shortSupplied);
      expect(r.receivedMilli, 180 * milliPerUnit);
      expect(r.acceptedMilli, 180 * milliPerUnit);
      expect(r.pendingMilli, 20 * milliPerUnit);
      expect(codes(r), <String>['shortSupply']);
      expect(messages(r), contains('received 180 bag'));
      expect(messages(r), contains('ordered 200 bag'));
      expect(messages(r), contains('short by 20 bag'));
    });
  });

  group('over-supply beyond the PO', () {
    test('220 received against 200 ordered is flagged, with the excess', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 220 * milliPerUnit);
      final r = reconcilePoLine(cementLine, log);

      expect(r.status, DeliveryStatus.overSupplied);
      expect(r.receivedMilli, 220 * milliPerUnit);
      expect(r.pendingMilli, -20 * milliPerUnit);
      expect(codes(r), contains('overSupply'));
      expect(messages(r), contains('received 220 bag'));
      expect(messages(r), contains('ordered 200 bag'));
      expect(messages(r), contains('20 bag more than this order line covers'));
      expect(
        messages(r),
        contains('no rate on this line'),
        reason: 'over-supply is how over-billing starts',
      );
    });
  });

  group('rejections', () {
    test('a partial reject keeps received, rejected and accepted apart', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-1',
        received: 200 * milliPerUnit,
        rejected: 15 * milliPerUnit,
      );
      final r = reconcilePoLine(cementLine, log);

      expect(r.receivedMilli, 200 * milliPerUnit);
      expect(r.rejectedMilli, 15 * milliPerUnit);
      expect(r.acceptedMilli, 185 * milliPerUnit);
      expect(r.status, DeliveryStatus.shortAfterRejection);
      expect(
        codes(r),
        containsAll(<String>['partialReject', 'shortAfterReject']),
      );
      expect(messages(r), contains('rejected 15 bag of 200 bag received'));
      expect(messages(r), contains('185 bag accepted into stock'));
      expect(messages(r), contains('Accepted 185 bag against ordered 200 bag'));
      expect(r.pendingMilli, 15 * milliPerUnit);
    });

    test(
      'a full reject: goods received, all sent back, stock must not increase',
      () {
        final log = <RegisterEntry>[];
        receipt(
          log,
          challanNo: 'DC-1',
          received: 200 * milliPerUnit,
          rejected: 200 * milliPerUnit,
        );
        final r = reconcilePoLine(cementLine, log);

        expect(r.status, DeliveryStatus.fullyRejected);
        expect(r.receivedMilli, 200 * milliPerUnit);
        expect(r.acceptedMilli, 0);
        expect(codes(r), contains('fullReject'));
        expect(messages(r), contains('all 200 bag received was refused'));
        expect(messages(r), contains('Site stock did not move'));

        // The point of the case: the register says 200 bags arrived AND that
        // the site holds none of them.
        final stock = siteStock(log, <String>{cementLine.id});
        expect(stock, hasLength(1));
        expect(stock.single.acceptedMilli, 0);
        expect(stock.single.onHandMilli, 0);
      },
    );
  });

  group('more than one delivery against the same line', () {
    test('a second challan is added to the first, not replacing it', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 120 * milliPerUnit);
      var r = reconcilePoLine(cementLine, log);
      expect(r.status, DeliveryStatus.shortSupplied);
      expect(r.receiptCount, 1);

      receipt(log, challanNo: 'DC-2', received: 80 * milliPerUnit);
      r = reconcilePoLine(cementLine, log);

      expect(r.receiptCount, 2);
      expect(r.receivedMilli, 200 * milliPerUnit);
      expect(r.acceptedMilli, 200 * milliPerUnit);
      expect(r.status, DeliveryStatus.complete);
      expect(r.flags, isEmpty);
      expect(r.pendingMilli, 0);
    });

    test('two deliveries can together overshoot the order', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 150 * milliPerUnit);
      receipt(log, challanNo: 'DC-2', received: 100 * milliPerUnit);
      final r = reconcilePoLine(cementLine, log);

      expect(r.status, DeliveryStatus.overSupplied);
      expect(r.receivedMilli, 250 * milliPerUnit);
      expect(messages(r), contains('50 bag more than this order line covers'));
    });
  });

  group('a challan in a different unit from the order', () {
    test('is refused, never converted, and names both quantities', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-1',
        received: 10000 * milliPerUnit,
        unit: QtyUnit.kg,
      );
      final r = reconcilePoLine(cementLine, log);

      expect(r.status, DeliveryStatus.unitMismatch);
      expect(r.receivedMilli, isNull, reason: 'nothing can be reconciled');
      expect(codes(r), <String>['unitMismatch']);
      expect(messages(r), contains('counted in kg'));
      expect(messages(r), contains('10000 kg'));
      expect(messages(r), contains('orders in bag'));
      expect(messages(r), contains('200 bag'));
      expect(messages(r), contains('does not convert between units'));
    });

    test('the form refuses it before it can be written', () {
      final book = Book(
        orders: const <PurchaseOrder>[
          PurchaseOrder(
            number: 'PO-1',
            supplier: 'Shree Traders',
            lines: <PoLine>[cementLine],
          ),
        ],
      );
      final problem = book.problemWithReceipt(
        material: 'OPC 53 cement',
        unit: QtyUnit.kg,
        receivedMilli: 10000 * milliPerUnit,
        acceptedMilli: 10000 * milliPerUnit,
        rejectedMilli: 0,
        challanNo: 'DC-1',
        poNumber: 'PO-1',
        poLineId: 'l-1',
      );
      expect(problem, contains('never converts between units'));
    });
  });

  group('a challan with no matching PO', () {
    test('reads as "no PO linked" and stays out of site stock', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-77',
        received: 50 * milliPerUnit,
        poNumber: null,
        poLineId: null,
      );

      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );

      expect(review.unlinked, hasLength(1));
      expect(review.unlinked.single.reason, UnlinkedReason.noPoLinked);
      expect(review.unlinked.single.message, contains('no PO linked'));
      expect(review.unlinked.single.message, contains('NOT'));
      expect(review.unlinked.single.message, contains('50 bag'));

      // Nothing reached stock, and the ordered line still reads as unwritten.
      expect(review.stock, isEmpty);
      expect(
        review.lines.single.status,
        DeliveryStatus.noChallanRecorded,
        reason: 'an unlinked challan is not evidence about this order line',
      );
    });

    test('a PO link pointing at a line this book does not hold is loud', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-88',
        received: 50 * milliPerUnit,
        poNumber: 'PO-9',
        poLineId: 'l-missing',
      );

      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );

      expect(review.unlinked, hasLength(1));
      expect(review.unlinked.single.reason, UnlinkedReason.poLineNotFound);
      expect(review.unlinked.single.message, contains('is not in this book'));
      expect(review.stock, isEmpty, reason: 'never silently into stock');
    });

    test('a correction that links the order brings it into stock', () {
      final log = <RegisterEntry>[];
      final orphan = receipt(
        log,
        challanNo: 'DC-77',
        received: 50 * milliPerUnit,
        poNumber: null,
        poLineId: null,
      );
      log.add(
        RegisterEntry.appendedTo(
          log,
          id: 'r-fix',
          kind: RegisterEntryKind.gateReceipt,
          recordedAt: DateTime.utc(2026, 12, 15, 11, 0),
          eventDate: DateTime.utc(2026, 12, 15),
          material: 'OPC 53 cement',
          unit: QtyUnit.bag,
          receivedMilli: 50 * milliPerUnit,
          acceptedMilli: 50 * milliPerUnit,
          challanNo: 'DC-77',
          supplier: 'Shree Traders',
          poNumber: 'PO-1',
          poLineId: 'l-1',
          supersedesId: orphan.id,
        ),
      );

      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );

      expect(review.unlinked, isEmpty);
      expect(review.stock.single.onHandMilli, 50 * milliPerUnit);
      expect(review.lines.single.status, DeliveryStatus.shortSupplied);
      expect(review.lines.single.receivedMilli, 50 * milliPerUnit);
      expect(
        review.lines.single.receiptCount,
        1,
        reason: 'the superseded row is not counted twice',
      );
      expect(verifyChain(log).isIntact, isTrue);
    });
  });

  group('site stock is replayed, never stored', () {
    test('accepted in, issued out', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-1',
        received: 200 * milliPerUnit,
        rejected: 20 * milliPerUnit,
      );
      issue(log, issued: 100 * milliPerUnit);
      issue(log, issued: 30 * milliPerUnit);

      final stock = siteStock(log, <String>{cementLine.id});
      expect(stock, hasLength(1));
      expect(stock.single.acceptedMilli, 180 * milliPerUnit);
      expect(stock.single.issuedMilli, 130 * milliPerUnit);
      expect(stock.single.onHandMilli, 50 * milliPerUnit);
      expect(stock.single.onHandLabel, '50 bag');
      expect(stock.single.isNegative, isFalse);
    });

    test('the same material in two units stays two lines', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 200 * milliPerUnit);
      issue(log, issued: 5 * milliPerUnit, unit: QtyUnit.kg);

      final stock = siteStock(log, <String>{cementLine.id});
      expect(stock, hasLength(2));
      expect(
        stock.map((s) => s.unit),
        containsAll(<QtyUnit>[QtyUnit.bag, QtyUnit.kg]),
      );
    });

    test('issuing more than ever arrived shows as negative, loudly', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 10 * milliPerUnit);
      issue(log, issued: 25 * milliPerUnit);

      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );
      expect(review.negativeStock, hasLength(1));
      expect(review.negativeStock.single.onHandMilli, -15 * milliPerUnit);
      expect(review.negativeStock.single.onHandLabel, '-15 bag');
    });

    test('a superseded row is replayed once, in its corrected form', () {
      final log = <RegisterEntry>[];
      final first = receipt(
        log,
        challanNo: 'DC-1',
        received: 200 * milliPerUnit,
      );
      log.add(
        RegisterEntry.appendedTo(
          log,
          id: 'r-fix',
          kind: RegisterEntryKind.gateReceipt,
          recordedAt: DateTime.utc(2026, 12, 15, 10, 0),
          material: 'OPC 53 cement',
          unit: QtyUnit.bag,
          receivedMilli: 180 * milliPerUnit,
          acceptedMilli: 180 * milliPerUnit,
          challanNo: 'DC-1',
          supplier: 'Shree Traders',
          poNumber: 'PO-1',
          poLineId: 'l-1',
          supersedesId: first.id,
        ),
      );

      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );
      expect(review.stock.single.onHandMilli, 180 * milliPerUnit);
      expect(review.lines.single.receivedMilli, 180 * milliPerUnit);
    });
  });

  group('the whole site review', () {
    test('a supplier that does not match the order is named', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-1',
        received: 200 * milliPerUnit,
        supplier: 'Someone Else',
      );
      final book = Book(
        orders: const <PurchaseOrder>[
          PurchaseOrder(
            number: 'PO-1',
            supplier: 'Shree Traders',
            lines: <PoLine>[cementLine],
          ),
        ],
        register: log,
      );
      final flags = book.review().lines.single.flags;
      expect(flags.map((f) => f.code), contains('supplierMismatch'));
      expect(flags.map((f) => f.message).join(' '), contains('"Someone Else"'));
      expect(
        flags.map((f) => f.message).join(' '),
        contains('"Shree Traders"'),
      );
    });

    test('unchecked e-way numbers are counted, not quietly passed', () {
      final log = <RegisterEntry>[];
      receipt(
        log,
        challanNo: 'DC-1',
        received: 200 * milliPerUnit,
        eway: '123456789012',
      );
      final unchecked = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );
      expect(unchecked.ewayNotChecked, 1);
      expect(unchecked.ewayProblems, 0);

      final checked = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(
          ewayBillDigits: 12,
          ewayDigitsConfirmed: true,
        ),
      );
      expect(checked.ewayNotChecked, 0);
      expect(checked.ewayProblems, 0);
    });

    test('the chain check travels with the review', () {
      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 200 * milliPerUnit);
      final review = reviewSite(
        poLines: const <PoLine>[cementLine],
        log: log,
        rules: const RuleParameters(),
      );
      expect(review.chain.isIntact, isTrue);
    });
  });

  group('the book itself', () {
    test('an order cannot be written over, and the register only grows', () {
      var book = const Book().withOrder(
        const PurchaseOrder(
          number: 'PO-1',
          supplier: 'Shree Traders',
          lines: <PoLine>[cementLine],
        ),
      );
      expect(book.poLines, hasLength(1));
      expect(book.poLineById('l-1'), isNotNull);
      expect(book.poLineById('nope'), isNull);

      final log = <RegisterEntry>[];
      receipt(log, challanNo: 'DC-1', received: 200 * milliPerUnit);
      book = book.withEntry(log.single);
      expect(book.register, hasLength(1));
      expect(book.withEntry(log.single).register, hasLength(2));
    });

    test('a future-dated challan is refused', () {
      final book = Book(
        orders: const <PurchaseOrder>[
          PurchaseOrder(
            number: 'PO-1',
            supplier: 'Shree Traders',
            lines: <PoLine>[cementLine],
          ),
        ],
      );
      final problem = book.problemWithReceipt(
        material: 'OPC 53 cement',
        unit: QtyUnit.bag,
        receivedMilli: 1000,
        acceptedMilli: 1000,
        rejectedMilli: 0,
        challanNo: 'DC-1',
        poNumber: 'PO-1',
        poLineId: 'l-1',
        eventDate: DateTime.utc(2026, 12, 20),
        now: DateTime.utc(2026, 12, 15),
      );
      expect(problem, contains('in the future'));
    });

    test('an unreadable register row stops the whole book from opening', () {
      expect(
        () => Book.fromJson(<String, Object?>{
          'orders': <Object?>[],
          'register': <Object?>[
            <String, Object?>{'seq': 1, 'id': 'r-1', 'kind': 'receipt'},
          ],
        }),
        throwsFormatException,
      );
    });
  });
}
