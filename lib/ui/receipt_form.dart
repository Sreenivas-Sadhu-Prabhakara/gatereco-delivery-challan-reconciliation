import 'package:flutter/material.dart';

import '../data/book_store.dart';
import '../domain/purchase_order.dart';
import '../domain/quantity.dart';
import '../domain/reconcile.dart';
import '../domain/register.dart';
import '../domain/rules.dart';
import 'app_scope.dart';
import 'common.dart';
import 'theme.dart';

/// Recording one delivery at the gate.
///
/// The screen is built around the one distinction the paper register loses:
/// **received, rejected and accepted are three quantities.** The operator
/// counts what came off the lorry and says how much was refused; what goes
/// into stock is the subtraction, shown back before anything is saved.
class ReceiptFormScreen extends StatefulWidget {
  const ReceiptFormScreen({this.correcting, this.initialPoLineId, super.key});

  /// When set, this form writes a correction that supersedes that row. The
  /// original stays in the register.
  final RegisterEntry? correcting;

  /// Pre-selects an order line, when the form was opened from one.
  final String? initialPoLineId;

  @override
  State<ReceiptFormScreen> createState() => _ReceiptFormScreenState();
}

class _ReceiptFormScreenState extends State<ReceiptFormScreen> {
  final TextEditingController _challanNo = TextEditingController();
  final TextEditingController _supplier = TextEditingController();
  final TextEditingController _material = TextEditingController();
  final TextEditingController _received = TextEditingController();
  final TextEditingController _rejected = TextEditingController(text: '0');
  final TextEditingController _eway = TextEditingController();
  final TextEditingController _photoRef = TextEditingController();
  final TextEditingController _note = TextEditingController();

  String? _poLineId;
  QtyUnit _unit = QtyUnit.bag;
  DateTime? _challanDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final source = widget.correcting;
    if (source != null) {
      _challanNo.text = source.challanNo;
      _supplier.text = source.supplier;
      _material.text = source.material;
      _received.text = formatQtyDigits(source.receivedMilli);
      _rejected.text = formatQtyDigits(source.rejectedMilli);
      _eway.text = source.ewayBillNo;
      _photoRef.text = source.photoRef;
      _note.text = source.note;
      _poLineId = source.poLineId;
      _unit = source.unit;
      _challanDate = source.eventDate;
    } else {
      _poLineId = widget.initialPoLineId;
    }
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _challanNo,
      _supplier,
      _material,
      _received,
      _rejected,
      _eway,
      _photoRef,
      _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _receivedMilli => parseQtyMilli(_received.text);
  int? get _rejectedMilli =>
      _rejected.text.trim().isEmpty ? 0 : parseQtyMilli(_rejected.text);

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final lines = book.poLines;
    final line = _poLineId == null ? null : book.poLineById(_poLineId!);

    // A linked order line dictates the material and the unit. Nothing is
    // converted, so the unit is not the operator's to change here.
    if (line != null) {
      _unit = line.unit;
      if (_material.text != line.material) _material.text = line.material;
    }

    final received = _receivedMilli;
    final rejected = _rejectedMilli;
    final accepted = (received != null && rejected != null)
        ? received - rejected
        : null;

    String? problem;
    if (received == null) {
      problem = 'Write the received quantity as digits, e.g. 200 or 2.5.';
    } else if (rejected == null) {
      problem = 'Write the rejected quantity as digits, or 0.';
    } else if (rejected > received) {
      problem =
          'Rejected ${formatQty(rejected, _unit)} cannot be more than '
          'received ${formatQty(received, _unit)}.';
    } else {
      problem = book.problemWithReceipt(
        material: _material.text,
        unit: _unit,
        receivedMilli: received,
        acceptedMilli: accepted!,
        rejectedMilli: rejected,
        challanNo: _challanNo.text,
        poNumber: line?.poNumber,
        poLineId: line?.id,
        eventDate: _challanDate,
      );
    }

    final shape = checkEwayShape(_eway.text, book.rules);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.correcting == null
              ? 'Record a gate receipt'
              : 'Correct register row ${widget.correcting!.seq}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          if (widget.correcting != null)
            const NoticeCard(
              title: 'This writes a correction, it does not edit',
              body:
                  'The original row stays in the register, marked as '
                  'superseded. Both rows stay visible and both keep their '
                  'hashes. There is no way to remove either.',
              tone: NoticeTone.warn,
            ),
          _orderPicker(lines, line),
          const SizedBox(height: 12),
          TextField(
            controller: _challanNo,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Challan number',
              helperText:
                  'If the lorry came without a challan, write what you have - '
                  'a vehicle number or a gate pass.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          _challanDateField(),
          const SizedBox(height: 12),
          TextField(
            controller: _supplier,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Supplier on the challan',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _material,
            readOnly: line != null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Material',
              helperText: line != null
                  ? 'Taken from PO ${line.poNumber}. To record a different '
                        'material, pick another order line.'
                  : null,
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          _unitField(line),
          const SectionHeading('Count at the gate'),
          TextField(
            controller: _received,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Received (counted off the vehicle), ${_unit.code}',
              helperText:
                  'What physically arrived, before anything is refused.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _rejected,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Rejected and sent back, ${_unit.code}',
              helperText:
                  'Goods refused at the gate. Rejected goods never enter '
                  'stock, so they are not returned out of it afterwards.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          _preview(line, received, rejected, accepted, problem),
          const SectionHeading('e-way bill (India)'),
          TextField(
            controller: _eway,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'e-way bill number, if the challan carries one',
              helperText:
                  'Optional. Recorded as entered. Not required in the '
                  'Philippines.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 8),
          NoticeCard(
            title: switch (shape.shape) {
              EwayShape.notRecorded => 'No e-way bill number',
              EwayShape.notChecked => 'Shape not checked',
              EwayShape.matchesExpectedShape => 'Expected shape',
              EwayShape.wrongShape => 'Unexpected shape',
            },
            body: shape.message,
            tone: switch (shape.shape) {
              EwayShape.wrongShape => NoticeTone.alert,
              EwayShape.notChecked => NoticeTone.warn,
              EwayShape.matchesExpectedShape => NoticeTone.ok,
              EwayShape.notRecorded => NoticeTone.info,
            },
          ),
          const SectionHeading('Paperwork'),
          TextField(
            controller: _photoRef,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Challan photograph: where it is on this device',
              helperText:
                  'Photograph the challan with the camera and note where the '
                  'file is. The app records the reference only. It never '
                  'uploads the photograph and never puts it in an export.',
              helperMaxLines: 4,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 2,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Note (why it was refused, who counted it)',
            ),
          ),
          const SizedBox(height: 20),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                problem,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppTheme.alertInk),
              ),
            ),
          FilledButton(
            onPressed: problem != null || _saving
                ? null
                : () => _save(store, line, received!, accepted!, rejected!),
            child: Text(
              widget.correcting == null
                  ? 'Append to the gate register'
                  : 'Append the correction',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Appending cannot be undone. A mistake is fixed by appending a '
            'correction that names this row.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderPicker(List<PoLine> lines, PoLine? selected) {
    return DropdownButtonFormField<String?>(
      // Every item carries an explicit value, including the "no PO" one, so
      // nothing can be submitted as its own label text.
      initialValue: _poLineId,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Purchase order line'),
      items: <DropdownMenuItem<String?>>[
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('No PO linked (held out of site stock)'),
        ),
        for (final l in lines)
          DropdownMenuItem<String?>(
            value: l.id,
            child: Text(
              'PO ${l.poNumber}: ${l.material}, '
              '${formatQty(l.orderedMilli, l.unit)}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) => setState(() => _poLineId = value),
    );
  }

  Widget _unitField(PoLine? line) {
    if (line != null) {
      return FactRow(
        'Unit, from PO ${line.poNumber}',
        line.unit.code,
        strong: true,
      );
    }
    return DropdownButtonFormField<QtyUnit>(
      initialValue: _unit,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Unit on the challan'),
      items: <DropdownMenuItem<QtyUnit>>[
        for (final u in QtyUnit.values)
          DropdownMenuItem<QtyUnit>(
            value: u,
            child: Text('${u.code} (${u.label})'),
          ),
      ],
      onChanged: (value) => setState(() => _unit = value ?? _unit),
    );
  }

  Widget _challanDateField() {
    final now = DateTime.now();
    return OutlinedButton(
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: _challanDate ?? now,
          firstDate: DateTime(now.year - 3),
          lastDate: now,
          helpText: 'Date printed on the challan',
        );
        if (picked != null) setState(() => _challanDate = picked);
      },
      child: Text(
        _challanDate == null
            ? 'Date printed on the challan: not stated'
            : 'Date printed on the challan: ${isoDate(_challanDate)}',
      ),
    );
  }

  /// What the entry will say, worked out before it is written - including the
  /// mismatch flags the real reconciliation would raise.
  Widget _preview(
    PoLine? line,
    int? received,
    int? rejected,
    int? accepted,
    String? problem,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[
      FactRow(
        'Received',
        received == null ? 'not written yet' : formatQty(received, _unit),
        strong: true,
      ),
      FactRow(
        'Rejected, sent back',
        rejected == null ? 'not written yet' : formatQty(rejected, _unit),
      ),
      FactRow(
        'Accepted into site stock',
        accepted == null || accepted < 0
            ? 'not written yet'
            : formatQty(accepted, _unit),
        strong: true,
        ink: scheme.brightness == Brightness.dark
            ? const Color(0xFF7BDCA0)
            : AppTheme.okInk,
      ),
    ];

    if (line == null) {
      rows.add(const FactRow('Ordered', 'no PO linked - nothing to compare'));
    } else {
      rows.add(
        FactRow(
          'Ordered on this line',
          formatQty(line.orderedMilli, line.unit),
        ),
      );
      final store = BookScope.of(context);
      final existing = store.review.lines
          .where((l) => l.line.id == line.id)
          .toList();
      final already = existing.isEmpty ? null : existing.first.receivedMilli;
      rows.add(
        FactRow(
          'Already received against it',
          already == null
              ? 'no challan recorded yet'
              : formatQty(already, line.unit),
        ),
      );
    }

    final flags = _previewFlags(line, received, accepted, rejected, problem);

    return NoticeCard(
      title: 'What this entry will record',
      body: '',
      tone: flags.isEmpty ? NoticeTone.info : NoticeTone.alert,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ...rows,
          for (final f in flags) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              f.message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.brightness == Brightness.dark
                    ? const Color(0xFFFF8A80)
                    : AppTheme.alertInk,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Runs the real reconciliation over the register plus this draft, so the
  /// flags on screen are the flags that will be recorded.
  List<MismatchFlag> _previewFlags(
    PoLine? line,
    int? received,
    int? accepted,
    int? rejected,
    String? problem,
  ) {
    if (line == null ||
        problem != null ||
        received == null ||
        accepted == null) {
      return const <MismatchFlag>[];
    }
    final store = BookScope.of(context);
    final existing = effectiveEntries(store.book.register)
        .where(
          (e) =>
              e.isReceipt &&
              e.poLineId == line.id &&
              e.id != widget.correcting?.id,
        )
        .toList();
    final draft = RegisterEntry.appendedTo(
      store.book.register,
      id: 'draft',
      kind: RegisterEntryKind.gateReceipt,
      recordedAt: DateTime.now(),
      eventDate: _challanDate,
      material: _material.text.trim(),
      unit: _unit,
      receivedMilli: received,
      acceptedMilli: accepted,
      rejectedMilli: rejected ?? 0,
      challanNo: _challanNo.text.trim(),
      supplier: _supplier.text.trim(),
      poNumber: line.poNumber,
      poLineId: line.id,
    );
    return reconcilePoLine(line, <RegisterEntry>[...existing, draft]).flags;
  }

  Future<void> _save(
    BookStore store,
    PoLine? line,
    int received,
    int accepted,
    int rejected,
  ) async {
    setState(() => _saving = true);
    final error = await store.recordReceipt(
      challanNo: _challanNo.text,
      supplier: _supplier.text,
      material: _material.text,
      unit: _unit,
      receivedMilli: received,
      acceptedMilli: accepted,
      rejectedMilli: rejected,
      poNumber: line?.poNumber,
      poLineId: line?.id,
      challanDate: _challanDate,
      ewayBillNo: _eway.text,
      photoRef: _photoRef.text,
      note: _note.text,
      supersedesId: widget.correcting?.id,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Appended to the gate register.')),
    );
  }
}
