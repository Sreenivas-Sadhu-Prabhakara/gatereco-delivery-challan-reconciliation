import 'package:flutter/material.dart';

import '../data/book_store.dart';
import '../domain/quantity.dart';
import '../domain/reconcile.dart';
import '../domain/register.dart';
import 'app_scope.dart';
import 'common.dart';
import 'theme.dart';

/// Issuing material out of site stock to the works.
///
/// The other half of the running stock. Nothing is netted here: an issue is
/// its own register row, and stock is the replay of receipts and issues.
class IssueFormScreen extends StatefulWidget {
  const IssueFormScreen({this.correcting, this.material, this.unit, super.key});

  final RegisterEntry? correcting;

  /// Pre-fills the material when the form is opened from a stock line.
  final String? material;
  final QtyUnit? unit;

  @override
  State<IssueFormScreen> createState() => _IssueFormScreenState();
}

class _IssueFormScreenState extends State<IssueFormScreen> {
  final TextEditingController _material = TextEditingController();
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _note = TextEditingController();

  QtyUnit _unit = QtyUnit.bag;
  DateTime? _issueDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final source = widget.correcting;
    if (source != null) {
      _material.text = source.material;
      _quantity.text = formatQtyDigits(source.issuedMilli);
      _note.text = source.note;
      _unit = source.unit;
      _issueDate = source.eventDate;
    } else {
      _material.text = widget.material ?? '';
      _unit = widget.unit ?? QtyUnit.bag;
    }
  }

  @override
  void dispose() {
    _material.dispose();
    _quantity.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final issued = parseQtyMilli(_quantity.text);
    final problem = issued == null
        ? 'Write the issued quantity as digits, e.g. 50 or 2.5.'
        : validateMovement(
            kind: RegisterEntryKind.materialIssue,
            receivedMilli: 0,
            acceptedMilli: 0,
            rejectedMilli: 0,
            issuedMilli: issued,
            challanNo: '',
            material: _material.text,
          );

    final onHand = _onHand(store.review);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.correcting == null
              ? 'Issue from site stock'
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
                  'superseded.',
              tone: NoticeTone.warn,
            ),
          TextField(
            controller: _material,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Material',
              helperText:
                  'Spell it the way the receipts spell it. Two spellings are '
                  'two stock lines - this app will not guess that they are '
                  'the same material.',
              helperMaxLines: 4,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<QtyUnit>(
            initialValue: _unit,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: <DropdownMenuItem<QtyUnit>>[
              for (final u in QtyUnit.values)
                DropdownMenuItem<QtyUnit>(
                  value: u,
                  child: Text('${u.code} (${u.label})'),
                ),
            ],
            onChanged: (value) => setState(() => _unit = value ?? _unit),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Issued out, ${_unit.code}'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: _issueDate ?? now,
                firstDate: DateTime(now.year - 3),
                lastDate: now,
                helpText: 'Date the material was issued',
              );
              if (picked != null) setState(() => _issueDate = picked);
            },
            child: Text(
              _issueDate == null
                  ? 'Date issued (as stated): not stated'
                  : 'Date issued (as stated): ${isoDate(_issueDate)}',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 2,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Issued to / note'),
          ),
          const SizedBox(height: 16),
          NoticeCard(
            title: 'Against derived stock',
            body: onHand == null
                ? 'Nothing has been accepted into stock for this material '
                      'in ${_unit.code} yet. An issue will still be '
                      'recorded, and the stock will read as negative until '
                      'the receipt is written up.'
                : 'On hand now: ${formatQty(onHand, _unit)}'
                      '${issued != null && issued > onHand ? '. This issue is larger than that, so stock will read negative.' : ''}',
            tone: (onHand == null || (issued != null && issued > onHand))
                ? NoticeTone.warn
                : NoticeTone.info,
          ),
          const SizedBox(height: 12),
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
                : () => _save(store, issued!),
            child: const Text('Append to the gate register'),
          ),
        ],
      ),
    );
  }

  /// Derived stock for the material and unit on screen, or `null` when there
  /// is no stock line for them at all.
  int? _onHand(SiteReview review) {
    final key = _material.text.trim().toLowerCase();
    for (final s in review.stock) {
      if (s.unit == _unit && s.material.trim().toLowerCase() == key) {
        return s.onHandMilli;
      }
    }
    return null;
  }

  Future<void> _save(BookStore store, int issued) async {
    setState(() => _saving = true);
    final error = await store.recordIssue(
      material: _material.text,
      unit: _unit,
      issuedMilli: issued,
      issueDate: _issueDate,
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
