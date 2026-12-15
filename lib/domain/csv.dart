/// Exports: the register as evidence, and the reconciliation as a worksheet.
///
/// Both are plain CSV a spreadsheet can open and an auditor can re-check. The
/// register export carries each row's previous hash and own hash, so anyone
/// with a SHA-256 tool can re-walk the chain without this app.
///
/// What is deliberately left out: the challan photograph's path on the device.
/// A file path can carry a person's name, and an export leaves the device, so
/// the export says only whether a photograph is on file.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'book.dart';
import 'quantity.dart';
import 'reconcile.dart';
import 'register.dart';

/// One CSV row. Quotes a field when it holds a comma, a quote or a newline.
String csvRow(List<String> cells) => cells.map(_csvCell).join(',');

String _csvCell(String raw) {
  final value = raw.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
  if (value.contains(',') || value.contains('"')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

String _date(DateTime? at) => at == null ? '' : at.toUtc().toIso8601String();

/// The whole register, superseded rows included and marked as such.
String registerCsv(Book book) {
  final dead = supersededIds(book.register);
  final rows = <String>[
    csvRow(<String>[
      'seq',
      'recorded_at_utc',
      'event_date_asserted',
      'kind',
      'standing',
      'challan_no',
      'supplier',
      'po_number',
      'po_line_id',
      'material',
      'unit',
      'received',
      'accepted',
      'rejected',
      'issued',
      'eway_bill_no_unverified',
      'photo_on_file',
      'note',
      'supersedes_id',
      'canonical_form',
      'prev_hash',
      'hash',
    ]),
  ];
  for (final e in book.register) {
    rows.add(
      csvRow(<String>[
        '${e.seq}',
        _date(e.recordedAt),
        _date(e.eventDate),
        e.kind.code,
        dead.contains(e.id) ? 'superseded' : 'stands',
        e.challanNo,
        e.supplier,
        e.poNumber ?? 'NO PO LINKED',
        e.poLineId ?? '',
        e.material,
        e.unit.code,
        e.isReceipt ? formatQtyDigits(e.receivedMilli) : '',
        e.isReceipt ? formatQtyDigits(e.acceptedMilli) : '',
        e.isReceipt ? formatQtyDigits(e.rejectedMilli) : '',
        e.isIssue ? formatQtyDigits(e.issuedMilli) : '',
        e.ewayBillNo,
        e.photoRef.isEmpty ? 'no' : 'yes',
        e.note,
        e.supersedesId ?? '',
        e.canonicalVersion,
        e.prevHash,
        e.hash,
      ]),
    );
  }
  return rows.join('\n');
}

/// The reconciliation worksheet: one row per order line.
///
/// A line with no challan recorded prints `not recorded`, never `0` - the
/// whole point of the sheet is that those are different claims.
String reconciliationCsv(Book book, SiteReview review) {
  final rows = <String>[
    csvRow(<String>[
      'po_number',
      'po_line_id',
      'material',
      'unit',
      'ordered',
      'received',
      'accepted',
      'rejected',
      'pending_against_order',
      'receipts',
      'status',
      'flags',
    ]),
  ];
  for (final l in review.lines) {
    rows.add(
      csvRow(<String>[
        l.line.poNumber,
        l.line.id,
        l.line.material,
        l.line.unit.code,
        formatQtyDigits(l.line.orderedMilli),
        l.receivedMilli == null
            ? 'not recorded'
            : formatQtyDigits(l.receivedMilli!),
        l.acceptedMilli == null
            ? 'not recorded'
            : formatQtyDigits(l.acceptedMilli!),
        l.rejectedMilli == null
            ? 'not recorded'
            : formatQtyDigits(l.rejectedMilli!),
        l.pendingMilli == null
            ? 'not recorded'
            : formatQtyDigits(l.pendingMilli!),
        '${l.receiptCount}',
        l.status.headline,
        l.flags.map((f) => f.message).join(' | '),
      ]),
    );
  }
  for (final u in review.unlinked) {
    rows.add(
      csvRow(<String>[
        u.entry.poNumber ?? 'NO PO LINKED',
        u.entry.poLineId ?? '',
        u.entry.material,
        u.entry.unit.code,
        'no order line',
        formatQtyDigits(u.entry.receivedMilli),
        formatQtyDigits(u.entry.acceptedMilli),
        formatQtyDigits(u.entry.rejectedMilli),
        'not applicable',
        '1',
        'Not in stock: no PO linked',
        u.message,
      ]),
    );
  }
  return rows.join('\n');
}

/// Derived site stock, with the two halves it was derived from.
String stockCsv(SiteReview review) {
  final rows = <String>[
    csvRow(<String>[
      'material',
      'unit',
      'accepted_in',
      'issued_out',
      'on_hand_derived',
    ]),
  ];
  for (final s in review.stock) {
    rows.add(
      csvRow(<String>[
        s.material,
        s.unit.code,
        formatQtyDigits(s.acceptedMilli),
        formatQtyDigits(s.issuedMilli),
        formatQtyDigits(s.onHandMilli),
      ]),
    );
  }
  return rows.join('\n');
}
