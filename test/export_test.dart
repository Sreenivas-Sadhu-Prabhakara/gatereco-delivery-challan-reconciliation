import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/domain/book.dart';
import 'package:gatereco/domain/csv.dart';
import 'package:gatereco/domain/purchase_order.dart';
import 'package:gatereco/domain/quantity.dart';
import 'package:gatereco/domain/register.dart';

/// The export is what goes to the office, the auditor or the arbitrator, so it
/// has to carry the hashes, keep "not recorded" distinct from zero, and leave
/// the photograph's path on the device.
Book bookWithOneDelivery() {
  const line = PoLine(
    id: 'l-1',
    poNumber: 'PO-1',
    material: 'OPC 53 cement',
    orderedMilli: 200 * milliPerUnit,
    unit: QtyUnit.bag,
  );
  const unwritten = PoLine(
    id: 'l-2',
    poNumber: 'PO-1',
    material: 'River sand',
    orderedMilli: 30 * milliPerUnit,
    unit: QtyUnit.cum,
  );
  final log = <RegisterEntry>[];
  log.add(
    RegisterEntry.appendedTo(
      log,
      id: 'r-1',
      kind: RegisterEntryKind.gateReceipt,
      recordedAt: DateTime.utc(2026, 12, 15, 9, 30),
      eventDate: DateTime.utc(2026, 12, 14),
      material: 'OPC 53 cement',
      unit: QtyUnit.bag,
      receivedMilli: 180 * milliPerUnit,
      acceptedMilli: 170 * milliPerUnit,
      rejectedMilli: 10 * milliPerUnit,
      challanNo: 'DC-1, lorry KA01AB1234',
      supplier: 'Shree Traders',
      poNumber: 'PO-1',
      poLineId: 'l-1',
      ewayBillNo: '123456789012',
      photoRef: '/storage/emulated/0/DCIM/challan-ramesh-kumar.jpg',
      note: 'Ten bags torn',
    ),
  );
  return Book(
    siteName: 'Tower B',
    orders: const <PurchaseOrder>[
      PurchaseOrder(
        number: 'PO-1',
        supplier: 'Shree Traders',
        lines: <PoLine>[line, unwritten],
      ),
    ],
    register: log,
  );
}

void main() {
  test('a cell holding a comma is quoted, so the columns do not shift', () {
    expect(csvRow(<String>['a', 'b,c']), 'a,"b,c"');
    expect(csvRow(<String>['say "hi"']), '"say ""hi"""');
    expect(csvRow(<String>['two\nlines']), 'two lines');
  });

  test('the register export carries the three quantities and the hashes', () {
    final book = bookWithOneDelivery();
    final csv = registerCsv(book);
    final lines = csv.split('\n');

    expect(lines.first, contains('received,accepted,rejected'));
    expect(lines.first, contains('prev_hash,hash'));
    expect(lines, hasLength(2));
    expect(lines[1], contains('"DC-1, lorry KA01AB1234"'));
    expect(lines[1], contains('180,170,10'));
    expect(lines[1], contains(book.register.single.hash));
    expect(lines[1], contains(entryCanonicalV1));
    expect(lines[1], contains('stands'));
  });

  test('the export never carries where a photograph sits on the device', () {
    final csv = registerCsv(bookWithOneDelivery());
    expect(csv, isNot(contains('ramesh')));
    expect(csv, isNot(contains('/storage/')));
    expect(csv, contains('photo_on_file'));
    expect(csv.split('\n')[1], contains('yes'));
  });

  test('the e-way column says in its own name that it is unverified', () {
    expect(
      registerCsv(bookWithOneDelivery()),
      contains('eway_bill_no_unverified'),
    );
  });

  test('a line with no challan prints "not recorded", never 0', () {
    final book = bookWithOneDelivery();
    final csv = reconciliationCsv(book, book.review());
    final sandRow = csv
        .split('\n')
        .firstWhere((l) => l.startsWith('PO-1,l-2,'));

    final cells = sandRow.split(',');
    expect(cells[4], '30', reason: 'ordered is known');
    for (final column in <int>[5, 6, 7, 8]) {
      expect(
        cells[column],
        'not recorded',
        reason: 'a missing challan must never read as a zero delivery',
      );
    }
    expect(cells[9], '0', reason: 'zero challans recorded, which is known');
    expect(sandRow, contains('No challan recorded'));
  });

  test('the reconciliation sheet shows the mismatch sentence', () {
    final book = bookWithOneDelivery();
    final csv = reconciliationCsv(book, book.review());
    expect(csv, contains('Short supply'));
    expect(csv, contains('received 180 bag'));
    expect(csv, contains('ordered 200 bag'));
  });

  test('derived stock exports the two halves it came from', () {
    final book = bookWithOneDelivery();
    final csv = stockCsv(book.review());
    expect(
      csv.split('\n').first,
      'material,unit,accepted_in,issued_out,on_hand_derived',
    );
    expect(csv, contains('OPC 53 cement,bag,170,0,170'));
  });

  test('a book survives storage and reads back with its hashes intact', () {
    final book = bookWithOneDelivery();
    final back = Book.fromJson(book.toJson());
    expect(back.register.single.hash, book.register.single.hash);
    expect(back.review().chain.isIntact, isTrue);
    expect(back.siteName, 'Tower B');
    expect(back.poLines, hasLength(2));
  });
}
