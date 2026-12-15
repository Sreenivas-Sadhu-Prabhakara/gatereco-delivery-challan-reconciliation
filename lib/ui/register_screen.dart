import 'package:flutter/material.dart';

import '../domain/csv.dart';
import '../domain/quantity.dart';
import '../domain/register.dart';
import 'app_scope.dart';
import 'common.dart';
import 'issue_form.dart';
import 'receipt_form.dart';

/// The register itself, newest row first, with the chain check over it.
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final chain = store.review.chain;
    final dead = supersededIds(book.register);
    final rows = book.register.reversed.toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: <Widget>[
        NoticeCard(
          title: chain.isIntact
              ? 'Chain intact across ${chain.rowsChecked} rows'
              : 'Chain broken at row ${chain.brokenSeq}',
          body: chain.isIntact
              ? '${chain.message} Each row hashes the row before it, so a '
                    'changed, removed or reordered row breaks every row after '
                    'it.'
              : chain.message,
          tone: chain.isIntact ? NoticeTone.ok : NoticeTone.alert,
        ),
        if (book.register.isNotEmpty)
          NoticeCard(
            title: 'Seal',
            body:
                'The last row hashes to:\n${book.register.last.hash}\n\n'
                'Send this to whoever needs to hold you to the register. A '
                'register that later disagrees with a seal they already have '
                'has been changed.',
            tone: NoticeTone.info,
            child: OutlinedButton(
              onPressed: () =>
                  copyOut(context, book.register.last.hash, 'The seal'),
              child: const Text('Copy the seal'),
            ),
          ),
        const SectionHeading('Take it off the device'),
        OutlinedButton(
          onPressed: () => copyOut(context, registerCsv(book), 'The register'),
          child: const Text('Copy the register as CSV'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => copyOut(
            context,
            reconciliationCsv(book, store.review),
            'The reconciliation',
          ),
          child: const Text('Copy the reconciliation as CSV'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () =>
              copyOut(context, stockCsv(store.review), 'The stock'),
          child: const Text('Copy derived stock as CSV'),
        ),
        const SizedBox(height: 8),
        Text(
          'Copying puts the text on this device\'s clipboard. Nothing is sent '
          'anywhere: you paste it where you want it. The export leaves out '
          'where challan photographs sit on the device.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        SectionHeading('Register (${book.register.length} rows)'),
        if (rows.isEmpty)
          const Text(
            'Nothing recorded yet. The first gate receipt starts the chain.',
          ),
        for (final r in rows)
          _RegisterRow(entry: r, superseded: dead.contains(r.id)),
      ],
    );
  }
}

class _RegisterRow extends StatelessWidget {
  const _RegisterRow({required this.entry, required this.superseded});

  final RegisterEntry entry;
  final bool superseded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Row ${entry.seq}: '
                    '${entry.isReceipt ? 'gate receipt' : 'issue out'}'
                    '${entry.isCorrection ? ' (correction)' : ''}',
                    style: text.titleMedium?.copyWith(
                      decoration: superseded
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
                if (superseded)
                  Text(
                    'superseded',
                    style: text.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            FactRow('Material', '${entry.material} (${entry.unit.code})'),
            if (entry.isReceipt) ...<Widget>[
              FactRow('Challan', entry.challanNo),
              FactRow(
                'Supplier',
                entry.supplier.isEmpty ? 'not stated' : entry.supplier,
              ),
              FactRow(
                'Purchase order',
                entry.hasPoLink
                    ? '${entry.poNumber} line ${entry.poLineId}'
                    : 'NO PO LINKED - not in stock',
              ),
              FactRow('Received', formatQty(entry.receivedMilli, entry.unit)),
              FactRow('Rejected', formatQty(entry.rejectedMilli, entry.unit)),
              FactRow(
                'Accepted',
                formatQty(entry.acceptedMilli, entry.unit),
                strong: true,
              ),
              if (entry.ewayBillNo.isNotEmpty)
                FactRow('e-way bill (not verified)', entry.ewayBillNo),
              if (entry.photoRef.isNotEmpty)
                FactRow('Photograph on this device', entry.photoRef),
            ] else
              FactRow(
                'Issued out',
                formatQty(entry.issuedMilli, entry.unit),
                strong: true,
              ),
            FactRow('Date asserted on paper', isoDate(entry.eventDate)),
            FactRow(
              'Written into the register at',
              isoDateTime(entry.recordedAt),
            ),
            if (entry.note.isNotEmpty) FactRow('Note', entry.note),
            if (entry.supersedesId != null)
              FactRow('Supersedes entry', entry.supersedesId!),
            FactRow('Hash', entry.hash),
            if (!superseded) ...<Widget>[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => entry.isReceipt
                        ? ReceiptFormScreen(correcting: entry)
                        : IssueFormScreen(correcting: entry),
                  ),
                ),
                child: const Text('Append a correction'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
