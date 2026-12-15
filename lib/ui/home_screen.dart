import 'package:flutter/material.dart';

import '../domain/quantity.dart';
import 'app_scope.dart';
import 'common.dart';
import 'issue_form.dart';
import 'orders_screen.dart';
import 'receipt_form.dart';
import 'register_screen.dart';
import 'settings_screen.dart';

/// The shell: four places, one of them the gate.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const List<String> _titles = <String>[
    'GateReco',
    'Purchase orders',
    'Gate register',
    'Settings',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_tab])),
      body: IndexedStack(
        index: _tab,
        children: const <Widget>[
          GateScreen(),
          OrdersScreen(),
          RegisterScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.local_shipping_outlined),
            label: 'Gate',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            label: 'Register',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

/// What the site looks like right now: everything wrong first, stock second.
class GateScreen extends StatelessWidget {
  const GateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final review = store.review;
    final attention = review.linesNeedingAttention;
    final awaiting = review.linesAwaitingChallan;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: <Widget>[
        if (store.loadFailure != null)
          NoticeCard(
            title: 'The stored register could not be read',
            body: store.loadFailure!,
            tone: NoticeTone.alert,
          ),
        if (store.saveError != null)
          NoticeCard(
            title: 'The last entry was not saved',
            body: store.saveError!,
            tone: NoticeTone.alert,
          ),
        if (!store.isPersistent)
          const NoticeCard(
            title: 'Nothing is being kept on this device',
            body:
                'This device would not give the app any storage. The register '
                'on screen is real, but it will be gone when the app closes.',
            tone: NoticeTone.alert,
          ),
        if (!review.chain.isIntact)
          NoticeCard(
            title:
                'The register chain is broken at row '
                '${review.chain.brokenSeq}',
            body:
                '${review.chain.message} Rows after it cannot be trusted '
                'either. The stored data has been changed outside this app.',
            tone: NoticeTone.alert,
          ),
        for (final u in review.unlinked)
          NoticeCard(
            title: 'Received, but NOT in site stock',
            body: u.message,
            tone: NoticeTone.alert,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ReceiptFormScreen(correcting: u.entry),
                ),
              ),
              child: Text('Append a correction to row ${u.entry.seq}'),
            ),
          ),
        for (final s in review.negativeStock)
          NoticeCard(
            title: 'Stock has gone negative: ${s.material}',
            body:
                'Issued ${formatQty(s.issuedMilli, s.unit)} against '
                '${formatQty(s.acceptedMilli, s.unit)} ever accepted into '
                'stock - ${s.onHandLabel} on hand. Either a receipt has not '
                'been written up, or an issue is wrong. Correct the register.',
            tone: NoticeTone.alert,
          ),
        if (review.ewayProblems > 0)
          NoticeCard(
            title:
                '${review.ewayProblems} e-way bill numbers do not have the '
                'expected shape',
            body:
                'Open the row in the register to see which. The shape is all '
                'this app can look at: it does not check any number with the '
                'e-way bill portal or any other authority.',
            tone: NoticeTone.alert,
          ),
        if (review.ewayNotChecked > 0)
          NoticeCard(
            title:
                '${review.ewayNotChecked} e-way bill numbers were not '
                'checked at all',
            body:
                'The expected length is not confirmed. Open Settings, check '
                'the current rules, and confirm it.',
            tone: NoticeTone.warn,
          ),

        const SectionHeading('Site stock, derived from the register'),
        if (review.stock.isEmpty)
          const Text(
            'Nothing has been accepted into stock yet. Stock is never stored '
            'as a number here: it is replayed from the register every time '
            'this screen is drawn.',
          )
        else
          for (final s in review.stock)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      s.material,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    FactRow('Accepted in', formatQty(s.acceptedMilli, s.unit)),
                    FactRow('Issued out', formatQty(s.issuedMilli, s.unit)),
                    FactRow('On hand', s.onHandLabel, strong: true),
                  ],
                ),
              ),
            ),

        const SectionHeading('Order lines needing attention'),
        if (attention.isEmpty)
          const Text('No mismatch on any order line that has a challan.')
        else
          for (final l in attention)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('PO ${l.line.poNumber}: ${l.line.material}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const SizedBox(height: 4),
                    Text(
                      'Ordered ${formatQty(l.line.orderedMilli, l.line.unit)}, '
                      'received ${l.label(l.receivedMilli)}, '
                      'accepted ${l.label(l.acceptedMilli)}',
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: StatusChip(l.status),
                    ),
                  ],
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PoLineScreen(poLineId: l.line.id),
                  ),
                ),
              ),
            ),

        if (awaiting.isNotEmpty) ...<Widget>[
          const SectionHeading('Order lines with no challan recorded'),
          NoticeCard(
            title: '${awaiting.length} order lines have no challan recorded',
            body:
                'That is not the same as nothing having been delivered. The '
                'app does not know what arrived against these lines, so it '
                'prints no quantity for them.',
            tone: NoticeTone.warn,
          ),
          for (final l in awaiting)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('PO ${l.line.poNumber}: ${l.line.material}'),
                subtitle: Text(
                  'Ordered ${formatQty(l.line.orderedMilli, l.line.unit)}, '
                  'received: not recorded',
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PoLineScreen(poLineId: l.line.id),
                  ),
                ),
              ),
            ),
        ],

        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ReceiptFormScreen()),
          ),
          child: const Text('Record a gate receipt'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const IssueFormScreen()),
          ),
          child: const Text('Issue material from stock'),
        ),
      ],
    );
  }
}
