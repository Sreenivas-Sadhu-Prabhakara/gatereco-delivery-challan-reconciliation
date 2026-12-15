import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/domain/quantity.dart';
import 'package:gatereco/domain/register.dart';

/// The register is the evidence in a short-supply or over-billing dispute, so
/// these tests are about the properties that make it evidence: it only ever
/// grows, it cannot be back-dated, a correction is a new row, and any change
/// to a stored row is found and named.
RegisterEntry receipt(
  List<RegisterEntry> log, {
  required String id,
  required String challanNo,
  required int received,
  int rejected = 0,
  String material = 'OPC 53 cement',
  QtyUnit unit = QtyUnit.bag,
  String? poNumber = 'PO-1',
  String? poLineId = 'l-1',
  DateTime? challanDate,
  String? supersedesId,
}) => RegisterEntry.appendedTo(
  log,
  id: id,
  kind: RegisterEntryKind.gateReceipt,
  recordedAt: DateTime.utc(2026, 12, 15, 9, 30),
  eventDate: challanDate,
  material: material,
  unit: unit,
  receivedMilli: received,
  acceptedMilli: received - rejected,
  rejectedMilli: rejected,
  challanNo: challanNo,
  supplier: 'Shree Traders',
  poNumber: poNumber,
  poLineId: poLineId,
  supersedesId: supersedesId,
);

void main() {
  group('a row has to add up before it can be written', () {
    test('received must equal accepted plus rejected', () {
      expect(
        () => RegisterEntry.appendedTo(
          <RegisterEntry>[],
          id: 'r-1',
          kind: RegisterEntryKind.gateReceipt,
          recordedAt: DateTime.utc(2026, 12, 15),
          material: 'sand',
          unit: QtyUnit.cum,
          receivedMilli: 10000,
          acceptedMilli: 9000,
          rejectedMilli: 0,
          challanNo: 'DC-9',
        ),
        throwsArgumentError,
      );
    });

    test('a receipt cannot issue material out at the same time', () {
      final problem = validateMovement(
        kind: RegisterEntryKind.gateReceipt,
        receivedMilli: 1000,
        acceptedMilli: 1000,
        rejectedMilli: 0,
        issuedMilli: 500,
        challanNo: 'DC-9',
        material: 'sand',
      );
      expect(problem, contains('cannot issue material out'));
    });

    test('a delivery with no identification at all is refused', () {
      final problem = validateMovement(
        kind: RegisterEntryKind.gateReceipt,
        receivedMilli: 1000,
        acceptedMilli: 1000,
        rejectedMilli: 0,
        issuedMilli: 0,
        challanNo: '   ',
        material: 'sand',
      );
      expect(problem, contains('challan number'));
    });

    test('a half-made PO link is refused', () {
      final problem = validateMovement(
        kind: RegisterEntryKind.gateReceipt,
        receivedMilli: 1000,
        acceptedMilli: 1000,
        rejectedMilli: 0,
        issuedMilli: 0,
        challanNo: 'DC-9',
        material: 'sand',
        poNumber: 'PO-1',
      );
      expect(problem, contains('both the order number and the order line'));
    });

    test('an issue is not made against a purchase order', () {
      final problem = validateMovement(
        kind: RegisterEntryKind.materialIssue,
        receivedMilli: 0,
        acceptedMilli: 0,
        rejectedMilli: 0,
        issuedMilli: 1000,
        challanNo: '',
        material: 'sand',
        poNumber: 'PO-1',
        poLineId: 'l-1',
      );
      expect(problem, contains('not made against a purchase order'));
    });
  });

  group('recording time and asserted date are separate', () {
    test('a late challan keeps its own date and its own recording stamp', () {
      final log = <RegisterEntry>[];
      final e = receipt(
        log,
        id: 'r-1',
        challanNo: 'DC-1',
        received: 200000,
        challanDate: DateTime.utc(2026, 12, 1),
      );
      expect(e.eventDate, DateTime.utc(2026, 12, 1));
      expect(e.recordedAt, DateTime.utc(2026, 12, 15, 9, 30));
      expect(e.eventDate!.isBefore(e.recordedAt), isTrue);
    });
  });

  group('the hash chain', () {
    test('the first row chains from the genesis hash', () {
      final e = receipt(
        <RegisterEntry>[],
        id: 'r-1',
        challanNo: 'DC-1',
        received: 1000,
      );
      expect(e.seq, 1);
      expect(e.prevHash, genesisHash);
      expect(e.hash, hasLength(64));
      expect(e.hash, e.recomputedHash());
    });

    test('each row chains to the one before and verifies', () {
      final log = <RegisterEntry>[];
      log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
      log.add(receipt(log, id: 'r-2', challanNo: 'DC-2', received: 50000));
      log.add(
        receipt(
          log,
          id: 'r-3',
          challanNo: 'DC-3',
          received: 50000,
          rejected: 10000,
        ),
      );

      expect(log[1].prevHash, log[0].hash);
      expect(log[2].prevHash, log[1].hash);
      final check = verifyChain(log);
      expect(check.isIntact, isTrue);
      expect(check.rowsChecked, 3);
    });

    test(
      'a quantity edited in the SERIALISED register is found, and the row is '
      'named',
      () {
        final log = <RegisterEntry>[];
        log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
        log.add(receipt(log, id: 'r-2', challanNo: 'DC-2', received: 80000));
        log.add(receipt(log, id: 'r-3', challanNo: 'DC-3', received: 20000));

        // Write it out, change row 2's accepted quantity by hand the way
        // somebody with a text editor would, and read it back.
        final wire =
            jsonDecode(jsonEncode(log.map((e) => e.toJson()).toList()))
                as List<Object?>;
        final tampered = wire[1]! as Map<String, Object?>;
        expect(tampered['acceptedMilli'], 80000);
        tampered['acceptedMilli'] = 100000;
        tampered['receivedMilli'] = 100000;

        final reread = wire.map(RegisterEntry.fromJson).toList();
        expect(reread[1].receivedMilli, 100000, reason: 'the edit took');

        final check = verifyChain(reread);
        expect(check.isIntact, isFalse);
        expect(check.brokenSeq, 2);
        expect(check.message, contains('Row 2'));
        expect(check.message, contains('contents have been changed'));
      },
    );

    test('a removed row is found at the position it left behind', () {
      final log = <RegisterEntry>[];
      log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
      log.add(receipt(log, id: 'r-2', challanNo: 'DC-2', received: 80000));
      log.add(receipt(log, id: 'r-3', challanNo: 'DC-3', received: 20000));

      final withoutMiddle = <RegisterEntry>[log[0], log[2]];
      final check = verifyChain(withoutMiddle);
      expect(check.isIntact, isFalse);
      expect(check.brokenSeq, 3);
      expect(check.message, contains('inserted, removed or reordered'));
    });

    test('reordering two rows is found', () {
      final log = <RegisterEntry>[];
      log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
      log.add(receipt(log, id: 'r-2', challanNo: 'DC-2', received: 80000));
      final check = verifyChain(<RegisterEntry>[log[1], log[0]]);
      expect(check.isIntact, isFalse);
      expect(check.brokenSeq, 2);
    });

    test('an empty register is intact', () {
      expect(verifyChain(<RegisterEntry>[]).isIntact, isTrue);
    });
  });

  group('the canonical form is version tagged', () {
    test('rows record the version they were hashed under', () {
      final e = receipt(
        <RegisterEntry>[],
        id: 'r-1',
        challanNo: 'DC-1',
        received: 1000,
      );
      expect(e.canonicalVersion, entryCanonicalV1);
      expect(e.canonicalForm(), startsWith('["$entryCanonicalV1"'));
      expect(e.toJson()['v'], entryCanonicalV1);
    });

    test('the canonical form is the bytes the hash is over', () {
      final e = receipt(
        <RegisterEntry>[],
        id: 'r-1',
        challanNo: 'DC-1',
        received: 1000,
      );
      expect(hashOfCanonical(e.canonicalForm()), e.hash);
    });

    test('a row hashed under a version this build cannot reproduce is a loud '
        'failure, not a false break', () {
      final e = receipt(
        <RegisterEntry>[],
        id: 'r-1',
        challanNo: 'DC-1',
        received: 1000,
      );
      final json = e.toJson();
      json['v'] = 'gatereco-entry-v99';
      final future = RegisterEntry.fromJson(json);
      expect(future.canonicalForm, throwsStateError);
      final check = verifyChain(<RegisterEntry>[future]);
      expect(check.isIntact, isFalse);
      expect(check.message, contains('gatereco-entry-v99'));
      expect(check.message, contains('cannot reproduce'));
    });
  });

  group('corrections', () {
    test('a correction is a new row and both rows stay', () {
      final log = <RegisterEntry>[];
      log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
      log.add(
        receipt(
          log,
          id: 'r-2',
          challanNo: 'DC-1',
          received: 90000,
          supersedesId: 'r-1',
        ),
      );

      expect(log, hasLength(2), reason: 'nothing is removed');
      expect(supersededIds(log), <String>{'r-1'});
      final standing = effectiveEntries(log);
      expect(standing.map((e) => e.id), <String>['r-2']);
      expect(standing.single.receivedMilli, 90000);
      expect(verifyChain(log).isIntact, isTrue);
    });

    test('an uncorrected register has nothing superseded', () {
      final log = <RegisterEntry>[];
      log.add(receipt(log, id: 'r-1', challanNo: 'DC-1', received: 100000));
      expect(supersededIds(log), isEmpty);
      expect(effectiveEntries(log), hasLength(1));
    });
  });

  group('reading a stored row back', () {
    test('survives a round trip exactly, hash included', () {
      final e = receipt(
        <RegisterEntry>[],
        id: 'r-1',
        challanNo: 'DC-1',
        received: 100000,
        rejected: 5000,
        challanDate: DateTime.utc(2026, 12, 14),
      );
      final back = RegisterEntry.fromJson(
        jsonDecode(jsonEncode(e.toJson())) as Object?,
      );
      expect(back.hash, e.hash);
      expect(back.recomputedHash(), e.hash);
      expect(back.receivedMilli, 100000);
      expect(back.rejectedMilli, 5000);
      expect(back.acceptedMilli, 95000);
      expect(back.eventDate, DateTime.utc(2026, 12, 14));
    });

    test('an unreadable row throws instead of quietly disappearing', () {
      expect(
        () => RegisterEntry.fromJson(<String, Object?>{'seq': 1}),
        throwsFormatException,
      );
      expect(
        () => RegisterEntry.fromJson(<String, Object?>{
          'seq': 1,
          'id': 'r-1',
          'kind': 'receipt',
          'unit': 'tonnes',
          'recordedAt': '2026-12-15T00:00:00Z',
          'material': 'cement',
        }),
        throwsFormatException,
        reason: 'an unknown unit is never guessed',
      );
    });
  });

  test('rejected goods never move stock, accepted goods do', () {
    final log = <RegisterEntry>[];
    final fullReject = receipt(
      log,
      id: 'r-1',
      challanNo: 'DC-1',
      received: 100000,
      rejected: 100000,
    );
    expect(fullReject.acceptedMilli, 0);
    expect(fullReject.stockDeltaMilli, 0);

    final partial = receipt(
      log,
      id: 'r-2',
      challanNo: 'DC-2',
      received: 100000,
      rejected: 25000,
    );
    expect(partial.stockDeltaMilli, 75000);
  });
}
