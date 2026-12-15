import 'package:flutter/foundation.dart';

import '../domain/book.dart';
import '../domain/purchase_order.dart';
import '../domain/quantity.dart';
import '../domain/reconcile.dart';
import '../domain/register.dart';
import 'book_repository.dart';

/// Holds the one book this device is showing and writes every change straight
/// to the device.
///
/// All the arithmetic lives in `lib/domain/`; this class only decides *when*
/// to save, where new ids come from, and that a register which failed to load
/// is never written to.
///
/// There is no edit and no delete. Every mutator here appends.
class BookStore extends ChangeNotifier {
  BookStore(this._repository) : _load = _repository.load() {
    _book = _load.book;
  }

  final BookRepository _repository;
  final BookLoad _load;

  late Book _book;
  Book get book => _book;

  SiteReview? _review;

  /// The reconciliation over the current book, worked out once per change.
  SiteReview get review => _review ??= _book.review();

  /// Set when storage held something unreadable. While this is set the app
  /// shows the register it could read, if any, and refuses every write.
  String? get loadFailure => _load.failure;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the row is safe.
  String? _saveError;
  String? get saveError => _saveError;

  bool get isPersistent => _repository.isPersistent;

  int _sequence = 0;

  /// Ids only have to be unique inside one device's book, so the clock plus a
  /// counter is enough and keeps the app free of another dependency.
  String _newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> _commit(Book next) async {
    _book = next;
    _review = null;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok
        ? null
        : 'This device would not store the last entry. It is in the register '
              'on screen but it is NOT saved.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  // ----------------------------------------------------------------- orders

  /// Adds a purchase order. Returns an explanation, or `null` on success.
  ///
  /// An order number that already exists is refused rather than replaced:
  /// orders have no edit path, because the register below them is evidence.
  Future<String?> addOrder({
    required String number,
    required String supplier,
    DateTime? orderDate,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final trimmed = number.trim();
    if (trimmed.isEmpty) return 'Write the purchase order number.';
    if (_book.orderByNumber(trimmed) != null) {
      return 'PO $trimmed is already in this book. Orders cannot be edited - '
          'add an amended order under its own number.';
    }
    await _commit(
      _book.withOrder(
        PurchaseOrder(
          number: trimmed,
          supplier: supplier.trim(),
          orderDate: orderDate,
        ),
      ),
    );
    return null;
  }

  /// Adds a line to an existing order.
  Future<String?> addPoLine({
    required String poNumber,
    required String material,
    required int orderedMilli,
    required QtyUnit unit,
    String rate = '',
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final order = _book.orderByNumber(poNumber);
    if (order == null) return 'PO $poNumber is not in this book.';
    if (material.trim().isEmpty) return 'Name the material.';
    if (orderedMilli <= 0) {
      return 'The ordered quantity must be greater than zero.';
    }
    if (orderedMilli > maxQtyMilli) {
      return 'That quantity is larger than this book will hold.';
    }
    final line = PoLine(
      id: _newId('l'),
      poNumber: order.number,
      material: material.trim(),
      orderedMilli: orderedMilli,
      unit: unit,
      rate: rate.trim(),
    );
    await _commit(_book.withOrder(order.withLine(line)));
    return null;
  }

  // --------------------------------------------------------------- register

  /// Appends a gate receipt, or a correction to one.
  ///
  /// Returns an explanation of the refusal, or `null` when the row was
  /// written. Received, accepted and rejected are three separate quantities
  /// and must add up; a unit that disagrees with the order is refused, never
  /// converted.
  Future<String?> recordReceipt({
    required String challanNo,
    required String supplier,
    required String material,
    required QtyUnit unit,
    required int receivedMilli,
    required int acceptedMilli,
    required int rejectedMilli,
    String? poNumber,
    String? poLineId,
    DateTime? challanDate,
    String ewayBillNo = '',
    String photoRef = '',
    String note = '',
    String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final problem = _book.problemWithReceipt(
      material: material,
      unit: unit,
      receivedMilli: receivedMilli,
      acceptedMilli: acceptedMilli,
      rejectedMilli: rejectedMilli,
      challanNo: challanNo,
      poNumber: poNumber,
      poLineId: poLineId,
      eventDate: challanDate,
      now: now,
    );
    if (problem != null) return problem;
    final correction = _checkCorrection(
      supersedesId,
      RegisterEntryKind.gateReceipt,
    );
    if (correction != null) return correction;

    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('r'),
          kind: RegisterEntryKind.gateReceipt,
          recordedAt: now,
          eventDate: challanDate,
          material: material.trim(),
          unit: unit,
          receivedMilli: receivedMilli,
          acceptedMilli: acceptedMilli,
          rejectedMilli: rejectedMilli,
          challanNo: challanNo.trim(),
          supplier: supplier.trim(),
          poNumber: poNumber,
          poLineId: poLineId,
          ewayBillNo: ewayBillNo.trim(),
          photoRef: photoRef.trim(),
          note: note.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  /// Appends an issue out of site stock, or a correction to one.
  ///
  /// An issue larger than the derived stock is **recorded**, not refused: the
  /// material has already left the store, and refusing the row would lose
  /// that. It shows up as negative stock, which the home screen shouts about.
  Future<String?> recordIssue({
    required String material,
    required QtyUnit unit,
    required int issuedMilli,
    DateTime? issueDate,
    String note = '',
    String? supersedesId,
  }) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    final now = DateTime.now();
    final problem = validateMovement(
      kind: RegisterEntryKind.materialIssue,
      receivedMilli: 0,
      acceptedMilli: 0,
      rejectedMilli: 0,
      issuedMilli: issuedMilli,
      challanNo: '',
      material: material,
    );
    if (problem != null) return problem;
    if (issueDate != null && issueDate.isAfter(now)) {
      return 'The issue date is in the future.';
    }
    final correction = _checkCorrection(
      supersedesId,
      RegisterEntryKind.materialIssue,
    );
    if (correction != null) return correction;

    await _commit(
      _book.withEntry(
        RegisterEntry.appendedTo(
          _book.register,
          id: _newId('i'),
          kind: RegisterEntryKind.materialIssue,
          recordedAt: now,
          eventDate: issueDate,
          material: material.trim(),
          unit: unit,
          issuedMilli: issuedMilli,
          note: note.trim(),
          supersedesId: supersedesId,
        ),
      ),
    );
    return null;
  }

  /// A correction must name a row that exists, of the same kind, that no other
  /// row has already superseded - otherwise the history forks and the sums
  /// double-count.
  String? _checkCorrection(String? supersedesId, RegisterEntryKind kind) {
    if (supersedesId == null) return null;
    final target = _book.entryById(supersedesId);
    if (target == null) {
      return 'The entry being corrected is not in this register.';
    }
    if (target.kind != kind) {
      return 'A ${kind.code} cannot supersede a ${target.kind.code}.';
    }
    if (supersededIds(_book.register).contains(supersedesId)) {
      return 'Register row ${target.seq} has already been corrected. Correct '
          'the row that stands, not the one it replaced.';
    }
    return null;
  }

  // --------------------------------------------------------------- settings

  /// Records the operator's own e-way bill digit count and marks it confirmed.
  /// Until this is done the app reports nothing about any number's shape.
  Future<String?> confirmEwayDigits(int digits) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    if (digits < 4 || digits > 40) {
      return 'Write the number of digits an e-way bill number has, between 4 '
          'and 40.';
    }
    await _commit(
      _book.copyWith(
        rules: _book.rules.copyWith(
          ewayBillDigits: digits,
          ewayDigitsConfirmed: true,
        ),
      ),
    );
    return null;
  }

  Future<String?> setSiteName(String name) async {
    final blocked = _writeBlocked();
    if (blocked != null) return blocked;
    await _commit(_book.copyWith(siteName: name.trim()));
    return null;
  }

  /// Nothing may be written onto a register the app could not read.
  String? _writeBlocked() => _load.failure;
}
