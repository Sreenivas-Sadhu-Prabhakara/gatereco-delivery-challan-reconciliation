import 'package:flutter/material.dart';

import '../domain/rules.dart';
import 'app_scope.dart';
import 'common.dart';

/// The parameters the operator owns, and the plain statement of what this app
/// cannot do.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _siteName = TextEditingController();
  final TextEditingController _ewayDigits = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _siteName.dispose();
    _ewayDigits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    if (!_loaded) {
      _siteName.text = book.siteName;
      _ewayDigits.text = '${book.rules.ewayBillDigits}';
      _loaded = true;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: <Widget>[
        const SectionHeading('This site'),
        TextField(
          controller: _siteName,
          decoration: const InputDecoration(
            labelText: 'Site name, printed on exports',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () async {
            final error = await store.setSiteName(_siteName.text);
            if (!context.mounted || error == null) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error)));
          },
          child: const Text('Save the site name'),
        ),

        const SectionHeading('e-way bill parameter'),
        NoticeCard(
          title: book.rules.ewayDigitsConfirmed
              ? 'Confirmed by you: ${book.rules.ewayBillDigits} digits'
              : 'Not confirmed - no shape is checked',
          body: book.rules.ewayDigitsConfirmed
              ? 'The app compares a recorded number against this length and '
                    'nothing else. It still does not check the number with any '
                    'authority.'
              : ewayDigitsUnconfirmedNotice,
          tone: book.rules.ewayDigitsConfirmed
              ? NoticeTone.ok
              : NoticeTone.warn,
        ),
        Text(
          'The e-way bill itself is required by $ewayBillRuleCitation. This '
          'app states no threshold, no validity period and no form number '
          'from that rule, and invents none: look them up on the e-way bill '
          'portal or ask your tax adviser. The only figure the app holds is '
          'how many digits a number has, and that figure is yours to check '
          'against the current rules.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ewayDigits,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Digits in an e-way bill number (check current rules)',
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () async {
            final digits = int.tryParse(_ewayDigits.text.trim());
            if (digits == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Write a number of digits.')),
              );
              return;
            }
            final error = await store.confirmEwayDigits(digits);
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  error ??
                      'Recorded as checked by you. The app still verifies '
                          'nothing with any authority.',
                ),
              ),
            );
          },
          child: const Text('I have checked the current rules: confirm'),
        ),

        const SectionHeading('Where the register lives'),
        Text(
          store.isPersistent
              ? 'In this app\'s own storage on this device, and nowhere else. '
                    'Anybody who can unlock this device and open this app can '
                    'read the whole register, including supplier names, '
                    'challan numbers and the paths of any challan '
                    'photographs. Lock the device.'
              : 'This device would not give the app any storage, so nothing '
                    'is being kept. The app still adds up what is on screen, '
                    'but it will all be gone when the app closes.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Text(
          'There is no account, no server, no sync and no backup. The app '
          'makes no network calls at all. Copy the register out as CSV now '
          'and then: that is the only backup, and you have to remember to '
          'take it.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),

        const SectionHeading('What this app does not do'),
        Text(
          'It does NOT verify an e-way bill with the e-way bill portal or any '
          'other authority. It records the number and, once you have '
          'confirmed the expected length, says whether the number has that '
          'many digits. Nothing more.\n\n'
          'It does NOT convert between units. A challan in kg against an '
          'order in bags is refused, because this app does not know what a '
          'bag of your material weighs.\n\n'
          'It does NOT check prices, rates or invoices. It compares '
          'quantities: ordered, received, accepted. The rate on an order is '
          'kept as text and never calculated with.\n\n'
          'It does NOT take the photograph. Photograph the challan with the '
          'camera app and note where the file is; the register keeps the '
          'reference, never the image, and never uploads it.\n\n'
          'It does NOT decide whether material is good. Who rejected what, '
          'and why, is yours to write in the note.\n\n'
          'It does NOT let anything be edited or deleted. Every correction is '
          'a new row naming the row it supersedes, and both stay.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        Text(
          'Part of Open MSME: open-source tools for micro and small '
          'businesses in India and the Philippines. MIT licensed.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
