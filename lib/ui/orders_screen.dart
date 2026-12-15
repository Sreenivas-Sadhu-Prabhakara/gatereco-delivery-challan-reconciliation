import 'package:flutter/material.dart';

import '../data/book_store.dart';
import '../domain/purchase_order.dart';
import '../domain/quantity.dart';
import '../domain/reconcile.dart';
import 'app_scope.dart';
import 'common.dart';
import 'receipt_form.dart';
import 'theme.dart';

/// The orders, each line with what the register says about it.
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final review = store.review;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: <Widget>[
        const NoticeCard(
          title: 'Orders cannot be edited',
          body:
              'An order is the quantity the register is checked against, so '
              'it is fixed once it is added. An amended order goes in under '
              'its own number and the old one stays.',
          tone: NoticeTone.info,
        ),
        FilledButton(
          onPressed: () => _addOrder(context, store),
          child: const Text('Add a purchase order'),
        ),
        if (book.orders.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text(
              'No purchase orders yet. Add the order first, then the gate can '
              'check a challan against it. A delivery with no order can still '
              'be recorded - it is held out of site stock until it is linked.',
            ),
          ),
        for (final order in book.orders) ...<Widget>[
          SectionHeading('PO ${order.number}'),
          Text(
            'Supplier: ${order.supplier.isEmpty ? 'not stated' : order.supplier}'
            '   Order date: ${isoDate(order.orderDate)}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          for (final line in order.lines)
            _LineTile(
              reco: review.lines.firstWhere((l) => l.line.id == line.id),
            ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _addLine(context, store, order),
            child: Text('Add a line to PO ${order.number}'),
          ),
        ],
      ],
    );
  }

  Future<void> _addOrder(BuildContext context, BookStore store) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _AddOrderSheet(store: store),
      );

  Future<void> _addLine(
    BuildContext context,
    BookStore store,
    PurchaseOrder order,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AddLineSheet(store: store, order: order),
  );
}

/// The sheets own their controllers so that they are disposed when the route
/// is gone, not while it is still animating out.
class _AddOrderSheet extends StatefulWidget {
  const _AddOrderSheet({required this.store});

  final BookStore store;

  @override
  State<_AddOrderSheet> createState() => _AddOrderSheetState();
}

class _AddOrderSheetState extends State<_AddOrderSheet> {
  final TextEditingController _number = TextEditingController();
  final TextEditingController _supplier = TextEditingController();
  DateTime? _orderDate;

  @override
  void dispose() {
    _number.dispose();
    _supplier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      16,
      16,
      16 + MediaQuery.of(context).viewInsets.bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'New purchase order',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _number,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'PO number'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _supplier,
          decoration: const InputDecoration(labelText: 'Supplier'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(
              context: context,
              initialDate: _orderDate ?? now,
              firstDate: DateTime(now.year - 5),
              lastDate: now,
              helpText: 'Date printed on the order',
            );
            if (picked != null) setState(() => _orderDate = picked);
          },
          child: Text('Order date (as stated): ${isoDate(_orderDate)}'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            final error = await widget.store.addOrder(
              number: _number.text,
              supplier: _supplier.text,
              orderDate: _orderDate,
            );
            if (!context.mounted) return;
            if (error != null) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(error)));
              return;
            }
            Navigator.of(context).pop();
          },
          child: const Text('Add the order'),
        ),
      ],
    ),
  );
}

class _AddLineSheet extends StatefulWidget {
  const _AddLineSheet({required this.store, required this.order});

  final BookStore store;
  final PurchaseOrder order;

  @override
  State<_AddLineSheet> createState() => _AddLineSheetState();
}

class _AddLineSheetState extends State<_AddLineSheet> {
  final TextEditingController _material = TextEditingController();
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _rate = TextEditingController();
  QtyUnit _unit = QtyUnit.bag;

  @override
  void dispose() {
    _material.dispose();
    _quantity.dispose();
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      16,
      16,
      16 + MediaQuery.of(context).viewInsets.bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'New line on PO ${widget.order.number}',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _material,
          decoration: const InputDecoration(labelText: 'Material'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<QtyUnit>(
          initialValue: _unit,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Unit the order is written in',
          ),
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
          decoration: InputDecoration(
            labelText: 'Ordered quantity, ${_unit.code}',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _rate,
          decoration: const InputDecoration(
            labelText: 'Rate as printed (kept as text, never calculated)',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            final ordered = parseQtyMilli(_quantity.text);
            if (ordered == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Write the ordered quantity as digits, e.g. 200 or 2.5.',
                  ),
                ),
              );
              return;
            }
            final error = await widget.store.addPoLine(
              poNumber: widget.order.number,
              material: _material.text,
              orderedMilli: ordered,
              unit: _unit,
              rate: _rate.text,
            );
            if (!context.mounted) return;
            if (error != null) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(error)));
              return;
            }
            Navigator.of(context).pop();
          },
          child: const Text('Add the line'),
        ),
      ],
    ),
  );
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.reco});

  final PoLineReconciliation reco;

  @override
  Widget build(BuildContext context) {
    final line = reco.line;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(line.material),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(
              'Ordered ${formatQty(line.orderedMilli, line.unit)}   '
              'accepted ${reco.label(reco.acceptedMilli)}',
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: StatusChip(reco.status),
            ),
          ],
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PoLineScreen(poLineId: line.id),
          ),
        ),
      ),
    );
  }
}

/// One order line in full: the three quantities, every flag, every receipt.
class PoLineScreen extends StatelessWidget {
  const PoLineScreen({required this.poLineId, super.key});

  final String poLineId;

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final matches = store.review.lines.where((l) => l.line.id == poLineId);
    if (matches.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order line')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: NoticeCard(
            title: 'That order line is not in this book',
            body:
                'It may have been in a book that was replaced. Nothing is '
                'shown rather than something that might be wrong.',
            tone: NoticeTone.alert,
          ),
        ),
      );
    }
    final reco = matches.first;
    final line = reco.line;
    final scheme = Theme.of(context).colorScheme;
    final alertInk = scheme.brightness == Brightness.dark
        ? const Color(0xFFFF8A80)
        : AppTheme.alertInk;

    return Scaffold(
      appBar: AppBar(title: Text('PO ${line.poNumber}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          Text(
            line.material,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          StatusChip(reco.status),
          const SizedBox(height: 16),
          FactRow(
            'Ordered',
            formatQty(line.orderedMilli, line.unit),
            strong: true,
          ),
          FactRow(
            'Received at the gate',
            reco.label(reco.receivedMilli),
            strong: true,
          ),
          FactRow('Rejected and sent back', reco.label(reco.rejectedMilli)),
          FactRow(
            'Accepted into site stock',
            reco.label(reco.acceptedMilli),
            strong: true,
          ),
          FactRow(
            'Still outstanding against the order',
            reco.label(reco.pendingMilli),
          ),
          FactRow('Challans recorded', '${reco.receiptCount}'),
          if (line.rate.isNotEmpty)
            FactRow('Rate as printed on the order', line.rate),
          const SizedBox(height: 8),
          if (reco.status == DeliveryStatus.noChallanRecorded)
            const NoticeCard(
              title: 'No challan recorded for this line',
              body:
                  'This is not the same as nothing having been delivered. The '
                  'app does not know what arrived against this line, and will '
                  'not print a quantity it does not have. If material did '
                  'arrive, record the challan.',
              tone: NoticeTone.warn,
            ),
          for (final flag in reco.flags)
            NoticeCard(
              title: 'Mismatch',
              body: flag.message,
              tone: NoticeTone.alert,
            ),
          const SectionHeading('Challans against this line'),
          if (reco.receipts.isEmpty)
            const Text('None recorded.')
          else
            for (final r in reco.receipts)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Challan ${r.challanNo}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      FactRow(
                        'Date on the challan (as stated)',
                        isoDate(r.eventDate),
                      ),
                      FactRow(
                        'Written into the register at',
                        isoDateTime(r.recordedAt),
                      ),
                      FactRow('Received', formatQty(r.receivedMilli, r.unit)),
                      FactRow(
                        'Rejected',
                        formatQty(r.rejectedMilli, r.unit),
                        ink: r.rejectedMilli > 0 ? alertInk : null,
                      ),
                      FactRow('Accepted', formatQty(r.acceptedMilli, r.unit)),
                      if (r.ewayBillNo.isNotEmpty)
                        FactRow('e-way bill (unverified)', r.ewayBillNo),
                      if (r.note.isNotEmpty) FactRow('Note', r.note),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ReceiptFormScreen(correcting: r),
                          ),
                        ),
                        child: Text('Append a correction to row ${r.seq}'),
                      ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReceiptFormScreen(initialPoLineId: line.id),
              ),
            ),
            child: const Text('Record a delivery against this line'),
          ),
        ],
      ),
    );
  }
}
