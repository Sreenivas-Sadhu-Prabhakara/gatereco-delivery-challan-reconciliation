/// The gate register: the evidence.
///
/// Every movement of material across the site gate is **appended** here and
/// never changed. There is no edit path and no delete path anywhere in this
/// app. A mistake is fixed by appending a correction that names the entry it
/// supersedes; both stay in the register and both are shown. Nothing can be
/// back-dated: [RegisterEntry.recordedAt] is taken from the device clock at
/// the moment of writing, while the date the operator asserts for the event
/// (the date printed on the challan) is a separate, separately-labelled field.
///
/// The register is hash-chained with SHA-256. Each entry's hash covers the
/// previous entry's hash and the entry's own canonical form, so changing,
/// reordering or removing any past row breaks every hash after it, and
/// [verifyChain] names the row where the break starts.
///
/// Running site stock is **never** stored. It is derived by replaying this
/// register - see `reconcile.dart`.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'quantity.dart';

/// The canonical form that an entry's hash is computed over.
///
/// **Tagged on purpose.** Every entry stores the version it was hashed under,
/// so adding a field later means adding `gatereco-entry-v2` and leaving old
/// entries hashing under v1 - an existing register keeps verifying instead of
/// reading as tampered with.
const String entryCanonicalV1 = 'gatereco-entry-v1';

/// Every canonical form this build can hash. An entry stored under anything
/// else is a failure, not a silent pass.
const Set<String> knownCanonicalVersions = <String>{entryCanonicalV1};

/// The hash the first entry chains from.
const String genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

/// What a register row records.
enum RegisterEntryKind {
  /// Material counted in at the gate against a delivery challan.
  gateReceipt('receipt'),

  /// Material taken out of site stock and issued to the works.
  materialIssue('issue');

  const RegisterEntryKind(this.code);

  /// Stored in the register and in exports; part of the hashed canonical form,
  /// so it must not change.
  final String code;

  static RegisterEntryKind? fromCode(String? code) {
    for (final k in RegisterEntryKind.values) {
      if (k.code == code) return k;
    }
    return null;
  }
}

/// One row of the gate register.
///
/// **Received, accepted and rejected are three different quantities.** Received
/// is what came off the lorry and was counted. Rejected is what was refused at
/// the gate and sent back. Accepted is what was taken into site stock, and only
/// accepted ever moves stock. `received == accepted + rejected` always, and the
/// constructor refuses anything else.
class RegisterEntry {
  /// Builds a row directly. Callers that are appending should use
  /// [RegisterEntry.appendedTo], which fills in [seq], [prevHash] and [hash].
  ///
  /// Throws [ArgumentError] when the quantities do not hold together, because
  /// a register row that does not add up must never reach storage.
  RegisterEntry({
    required this.seq,
    required this.id,
    required this.kind,
    required this.recordedAt,
    required this.material,
    required this.unit,
    required this.prevHash,
    required this.hash,
    this.canonicalVersion = entryCanonicalV1,
    this.eventDate,
    this.receivedMilli = 0,
    this.acceptedMilli = 0,
    this.rejectedMilli = 0,
    this.issuedMilli = 0,
    this.challanNo = '',
    this.supplier = '',
    this.poNumber,
    this.poLineId,
    this.ewayBillNo = '',
    this.photoRef = '',
    this.note = '',
    this.supersedesId,
  }) {
    final problem = validateMovement(
      kind: kind,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      issuedMilli: issuedMilli,
      challanNo: challanNo,
      material: material,
      poNumber: poNumber,
      poLineId: poLineId,
    );
    if (problem != null) {
      throw ArgumentError(problem);
    }
  }

  /// Appends a row to [log]: numbers it, chains it to the last hash and seals
  /// it. [log] must already be in register order.
  factory RegisterEntry.appendedTo(
    List<RegisterEntry> log, {
    required String id,
    required RegisterEntryKind kind,
    required DateTime recordedAt,
    required String material,
    required QtyUnit unit,
    DateTime? eventDate,
    int receivedMilli = 0,
    int acceptedMilli = 0,
    int rejectedMilli = 0,
    int issuedMilli = 0,
    String challanNo = '',
    String supplier = '',
    String? poNumber,
    String? poLineId,
    String ewayBillNo = '',
    String photoRef = '',
    String note = '',
    String? supersedesId,
  }) {
    final seq = log.isEmpty ? 1 : log.last.seq + 1;
    final prevHash = log.isEmpty ? genesisHash : log.last.hash;
    final fields = _canonicalFields(
      version: entryCanonicalV1,
      prevHash: prevHash,
      seq: seq,
      id: id,
      kind: kind,
      recordedAt: recordedAt,
      eventDate: eventDate,
      material: material,
      unit: unit,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      issuedMilli: issuedMilli,
      challanNo: challanNo,
      supplier: supplier,
      poNumber: poNumber,
      poLineId: poLineId,
      ewayBillNo: ewayBillNo,
      photoRef: photoRef,
      note: note,
      supersedesId: supersedesId,
    );
    return RegisterEntry(
      seq: seq,
      id: id,
      kind: kind,
      recordedAt: recordedAt,
      material: material,
      unit: unit,
      prevHash: prevHash,
      hash: hashOfCanonical(fields),
      eventDate: eventDate,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      issuedMilli: issuedMilli,
      challanNo: challanNo,
      supplier: supplier,
      poNumber: poNumber,
      poLineId: poLineId,
      ewayBillNo: ewayBillNo,
      photoRef: photoRef,
      note: note,
      supersedesId: supersedesId,
    );
  }

  /// Position in the register, from 1. Gaps or repeats break [verifyChain].
  final int seq;
  final String id;
  final RegisterEntryKind kind;

  /// Which canonical form this row was hashed under. See [entryCanonicalV1].
  final String canonicalVersion;

  /// **Device clock at the moment this row was written.** Never supplied by
  /// the operator, never editable: this is the anti-back-dating field.
  final DateTime recordedAt;

  /// **The date the operator asserts for the event** - the date printed on the
  /// challan, or the date material was issued. Hearsay, clearly labelled as
  /// such, and never used in place of [recordedAt].
  final DateTime? eventDate;

  /// The material as written on the challan (receipt) or on the issue slip.
  final String material;

  /// The unit the quantities below are counted in. Never converted.
  final QtyUnit unit;

  /// Receipt only: counted off the lorry at the gate.
  final int receivedMilli;

  /// Receipt only: taken into site stock. The only quantity that moves stock.
  final int acceptedMilli;

  /// Receipt only: refused at the gate and sent back with the vehicle.
  final int rejectedMilli;

  /// Issue only: taken out of site stock.
  final int issuedMilli;

  /// Receipt only: how the delivery identifies itself. Free text, because a
  /// lorry that arrives without paperwork still has to be recorded - write
  /// what you have (a vehicle number, a gate pass) rather than nothing.
  final String challanNo;

  final String supplier;

  /// The order this receipt was counted against. `null` means **no PO was
  /// linked** - the goods are recorded but do not enter site stock until a
  /// correction links them. See `reconcile.dart`.
  final String? poNumber;

  /// The order line, when one is linked. Always set together with [poNumber].
  final String? poLineId;

  /// Recorded as entered. This app never checks it with any authority.
  final String ewayBillNo;

  /// Where the challan photograph sits **on this device**. A reference only;
  /// the app neither uploads it nor includes it in exports.
  final String photoRef;

  final String note;

  /// When set, this row corrects the row with that id. Both stay in the
  /// register; the superseded row is shown struck through, not removed.
  final String? supersedesId;

  final String prevHash;
  final String hash;

  bool get isReceipt => kind == RegisterEntryKind.gateReceipt;
  bool get isIssue => kind == RegisterEntryKind.materialIssue;
  bool get isCorrection => supersedesId != null;

  /// True when a PO line is linked. Goods with no link never enter stock.
  bool get hasPoLink => poLineId != null && poNumber != null;

  Qty get received => Qty(receivedMilli, unit);
  Qty get accepted => Qty(acceptedMilli, unit);
  Qty get rejected => Qty(rejectedMilli, unit);
  Qty get issued => Qty(issuedMilli, unit);

  /// What this row does to site stock, in thousandths of [unit]: accepted
  /// goods in, issued goods out. Rejected goods are neither - they never
  /// entered, so they are not "returned" out again.
  int get stockDeltaMilli => acceptedMilli - issuedMilli;

  /// The exact bytes this row's hash is computed over, so an auditor can
  /// re-check an exported register with any SHA-256 tool.
  ///
  /// Throws [StateError] for a canonical version this build does not know,
  /// rather than hashing it under the current one and reporting a false break.
  String canonicalForm() {
    if (!knownCanonicalVersions.contains(canonicalVersion)) {
      throw StateError(
        'register row $seq was hashed under canonical form '
        '"$canonicalVersion", which this build cannot reproduce',
      );
    }
    return _canonicalFields(
      version: canonicalVersion,
      prevHash: prevHash,
      seq: seq,
      id: id,
      kind: kind,
      recordedAt: recordedAt,
      eventDate: eventDate,
      material: material,
      unit: unit,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      issuedMilli: issuedMilli,
      challanNo: challanNo,
      supplier: supplier,
      poNumber: poNumber,
      poLineId: poLineId,
      ewayBillNo: ewayBillNo,
      photoRef: photoRef,
      note: note,
      supersedesId: supersedesId,
    );
  }

  /// The hash this row should carry, recomputed from its own contents.
  String recomputedHash() => hashOfCanonical(canonicalForm());

  Map<String, Object?> toJson() => <String, Object?>{
    'seq': seq,
    'id': id,
    'kind': kind.code,
    'v': canonicalVersion,
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    if (eventDate != null) 'eventDate': eventDate!.toUtc().toIso8601String(),
    'material': material,
    'unit': unit.code,
    if (receivedMilli != 0) 'receivedMilli': receivedMilli,
    if (acceptedMilli != 0) 'acceptedMilli': acceptedMilli,
    if (rejectedMilli != 0) 'rejectedMilli': rejectedMilli,
    if (issuedMilli != 0) 'issuedMilli': issuedMilli,
    if (challanNo.isNotEmpty) 'challanNo': challanNo,
    if (supplier.isNotEmpty) 'supplier': supplier,
    if (poNumber != null) 'poNumber': poNumber,
    if (poLineId != null) 'poLineId': poLineId,
    if (ewayBillNo.isNotEmpty) 'ewayBillNo': ewayBillNo,
    if (photoRef.isNotEmpty) 'photoRef': photoRef,
    if (note.isNotEmpty) 'note': note,
    if (supersedesId != null) 'supersedesId': supersedesId,
    'prevHash': prevHash,
    'hash': hash,
  };

  /// Reads a row back from storage.
  ///
  /// Throws [FormatException] rather than returning `null` or skipping: a row
  /// of the evidence that cannot be read is a loud failure, not a thinner
  /// register. The caller surfaces it; nothing silently drops a movement.
  static RegisterEntry fromJson(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('register row is not a record');
    }
    final seq = raw['seq'];
    final id = raw['id'];
    final kind = RegisterEntryKind.fromCode(raw['kind'] as String?);
    final unit = QtyUnit.fromCode(raw['unit'] as String?);
    final recordedAt = DateTime.tryParse(
      raw['recordedAt'] is String ? raw['recordedAt'] as String : '',
    );
    if (seq is! int || seq < 1) {
      throw const FormatException('register row has no usable sequence number');
    }
    if (id is! String || id.isEmpty) {
      throw FormatException('register row $seq has no id');
    }
    if (kind == null) {
      throw FormatException('register row $seq has an unknown kind');
    }
    if (unit == null) {
      throw FormatException(
        'register row $seq has an unknown unit; this tool never guesses a unit',
      );
    }
    if (recordedAt == null) {
      throw FormatException('register row $seq has no recording time');
    }
    final material = raw['material'];
    if (material is! String || material.trim().isEmpty) {
      throw FormatException('register row $seq has no material');
    }
    final eventDate = raw['eventDate'];
    return RegisterEntry(
      seq: seq,
      id: id,
      kind: kind,
      canonicalVersion: raw['v'] is String
          ? raw['v'] as String
          : entryCanonicalV1,
      recordedAt: recordedAt,
      eventDate: eventDate is String ? DateTime.tryParse(eventDate) : null,
      material: material,
      unit: unit,
      receivedMilli: _int(raw['receivedMilli']),
      acceptedMilli: _int(raw['acceptedMilli']),
      rejectedMilli: _int(raw['rejectedMilli']),
      issuedMilli: _int(raw['issuedMilli']),
      challanNo: _str(raw['challanNo']),
      supplier: _str(raw['supplier']),
      poNumber: raw['poNumber'] is String ? raw['poNumber'] as String : null,
      poLineId: raw['poLineId'] is String ? raw['poLineId'] as String : null,
      ewayBillNo: _str(raw['ewayBillNo']),
      photoRef: _str(raw['photoRef']),
      note: _str(raw['note']),
      supersedesId: raw['supersedesId'] is String
          ? raw['supersedesId'] as String
          : null,
      prevHash: _str(raw['prevHash']),
      hash: _str(raw['hash']),
    );
  }

  static int _int(Object? v) => v is int ? v : 0;

  static String _str(Object? v) => v is String ? v : '';
}

/// Why a proposed movement cannot be written, or `null` when it holds
/// together. Shared by the entry constructor and the forms, so the UI can
/// explain the refusal before the operator presses save.
String? validateMovement({
  required RegisterEntryKind kind,
  required int receivedMilli,
  required int acceptedMilli,
  required int rejectedMilli,
  required int issuedMilli,
  required String challanNo,
  required String material,
  String? poNumber,
  String? poLineId,
}) {
  if (material.trim().isEmpty) return 'Name the material.';
  if (receivedMilli < 0 ||
      acceptedMilli < 0 ||
      rejectedMilli < 0 ||
      issuedMilli < 0) {
    return 'A quantity cannot be negative; the direction is carried by the '
        'kind of entry.';
  }
  if (receivedMilli > maxQtyMilli ||
      issuedMilli > maxQtyMilli ||
      acceptedMilli > maxQtyMilli ||
      rejectedMilli > maxQtyMilli) {
    return 'That quantity is larger than this register will hold.';
  }
  if ((poNumber == null) != (poLineId == null)) {
    return 'A PO link needs both the order number and the order line.';
  }
  switch (kind) {
    case RegisterEntryKind.gateReceipt:
      if (issuedMilli != 0) {
        return 'A gate receipt cannot issue material out at the same time.';
      }
      if (acceptedMilli + rejectedMilli != receivedMilli) {
        return 'Accepted ${formatQtyDigits(acceptedMilli)} plus rejected '
            '${formatQtyDigits(rejectedMilli)} must equal received '
            '${formatQtyDigits(receivedMilli)}.';
      }
      if (challanNo.trim().isEmpty) {
        return 'Write how this delivery identifies itself - the challan '
            'number, or a vehicle number if it came without one.';
      }
    case RegisterEntryKind.materialIssue:
      if (receivedMilli != 0 || acceptedMilli != 0 || rejectedMilli != 0) {
        return 'An issue out of stock cannot receive material at the '
            'same time.';
      }
      if (issuedMilli <= 0) {
        return 'An issue needs a quantity greater than zero.';
      }
      if (poNumber != null) {
        return 'An issue out of site stock is not made against a purchase '
            'order.';
      }
  }
  return null;
}

/// SHA-256 of a canonical form, lower-case hex.
String hashOfCanonical(String canonical) =>
    sha256.convert(utf8.encode(canonical)).toString();

/// The canonical form of one row: a JSON array, fields in a fixed order, the
/// previous hash second. Documented in the README so it can be re-checked by
/// hand.
String _canonicalFields({
  required String version,
  required String prevHash,
  required int seq,
  required String id,
  required RegisterEntryKind kind,
  required DateTime recordedAt,
  required DateTime? eventDate,
  required String material,
  required QtyUnit unit,
  required int receivedMilli,
  required int acceptedMilli,
  required int rejectedMilli,
  required int issuedMilli,
  required String challanNo,
  required String supplier,
  required String? poNumber,
  required String? poLineId,
  required String ewayBillNo,
  required String photoRef,
  required String note,
  required String? supersedesId,
}) => jsonEncode(<Object?>[
  version,
  prevHash,
  seq,
  id,
  kind.code,
  recordedAt.toUtc().toIso8601String(),
  eventDate?.toUtc().toIso8601String(),
  material,
  unit.code,
  receivedMilli,
  acceptedMilli,
  rejectedMilli,
  issuedMilli,
  challanNo,
  supplier,
  poNumber,
  poLineId,
  ewayBillNo,
  photoRef,
  note,
  supersedesId,
]);

/// The outcome of re-walking the chain.
class ChainCheck {
  const ChainCheck.intact(this.rowsChecked)
    : brokenSeq = null,
      message = 'Every row re-hashes to the hash it carries.';

  const ChainCheck.broken({
    required this.brokenSeq,
    required this.message,
    required this.rowsChecked,
  });

  /// `null` when the chain is intact, otherwise the register row number where
  /// the break starts. Rows after it cannot be trusted either.
  final int? brokenSeq;

  final String message;

  /// How many rows were read before the answer was reached.
  final int rowsChecked;

  bool get isIntact => brokenSeq == null;
}

/// Re-walks [log] and reports the first row that does not hold.
///
/// Checks three things per row: the sequence number follows the one before,
/// the stored previous hash is the previous row's hash, and the row's own
/// hash is what its contents produce. Any of the three failing means the
/// register has been edited outside this app.
ChainCheck verifyChain(List<RegisterEntry> log) {
  var expectedPrev = genesisHash;
  for (var i = 0; i < log.length; i++) {
    final entry = log[i];
    final expectedSeq = i + 1;
    if (entry.seq != expectedSeq) {
      return ChainCheck.broken(
        brokenSeq: entry.seq,
        message:
            'Row at position $expectedSeq is numbered ${entry.seq}: a row has '
            'been inserted, removed or reordered.',
        rowsChecked: i + 1,
      );
    }
    if (entry.prevHash != expectedPrev) {
      return ChainCheck.broken(
        brokenSeq: entry.seq,
        message:
            'Row ${entry.seq} does not chain to row ${entry.seq - 1}: it '
            'carries a different previous hash.',
        rowsChecked: i + 1,
      );
    }
    final String recomputed;
    try {
      recomputed = entry.recomputedHash();
    } on StateError catch (e) {
      return ChainCheck.broken(
        brokenSeq: entry.seq,
        message: e.message,
        rowsChecked: i + 1,
      );
    }
    if (recomputed != entry.hash) {
      return ChainCheck.broken(
        brokenSeq: entry.seq,
        message:
            'Row ${entry.seq} does not match its own hash: its contents have '
            'been changed since it was written.',
        rowsChecked: i + 1,
      );
    }
    expectedPrev = entry.hash;
  }
  return ChainCheck.intact(log.length);
}

/// The ids of rows that a later row supersedes.
Set<String> supersededIds(List<RegisterEntry> log) => <String>{
  for (final e in log)
    if (e.supersedesId != null) e.supersedesId!,
};

/// The rows that still stand: every row that no later row supersedes.
///
/// Superseded rows are not removed from the register; they are simply not
/// counted twice. Both versions remain visible in the register screen.
List<RegisterEntry> effectiveEntries(List<RegisterEntry> log) {
  final dead = supersededIds(log);
  return log.where((e) => !dead.contains(e.id)).toList();
}
