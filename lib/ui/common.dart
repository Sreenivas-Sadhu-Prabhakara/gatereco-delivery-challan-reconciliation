import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/reconcile.dart';
import 'theme.dart';

/// How loud a notice is.
enum NoticeTone { alert, warn, ok, info }

/// A boxed notice. Used for everything the operator must not scroll past:
/// a register that would not load, goods held out of stock, a broken chain.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    required this.title,
    required this.body,
    this.tone = NoticeTone.info,
    this.child,
    super.key,
  });

  final String title;
  final String body;
  final NoticeTone tone;
  final Widget? child;

  Color _ink(ColorScheme scheme) => switch (tone) {
    NoticeTone.alert =>
      scheme.brightness == Brightness.dark
          ? const Color(0xFFFF8A80)
          : AppTheme.alertInk,
    NoticeTone.warn =>
      scheme.brightness == Brightness.dark
          ? const Color(0xFFFFC46B)
          : AppTheme.pendingInk,
    NoticeTone.ok =>
      scheme.brightness == Brightness.dark
          ? const Color(0xFF7BDCA0)
          : AppTheme.okInk,
    NoticeTone.info => scheme.onSurfaceVariant,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = _ink(scheme);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border(left: BorderSide(color: ink, width: 5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: ink),
          ),
          if (body.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(body, style: Theme.of(context).textTheme.bodyMedium),
          ],
          if (child != null) ...<Widget>[const SizedBox(height: 10), child!],
        ],
      ),
    );
  }
}

/// The headline state of an order line, as a chip.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = switch (status) {
      DeliveryStatus.complete => NoticeTone.ok,
      DeliveryStatus.noChallanRecorded => NoticeTone.info,
      _ => NoticeTone.alert,
    };
    final ink = switch (tone) {
      NoticeTone.ok =>
        scheme.brightness == Brightness.dark
            ? const Color(0xFF7BDCA0)
            : AppTheme.okInk,
      NoticeTone.alert =>
        scheme.brightness == Brightness.dark
            ? const Color(0xFFFF8A80)
            : AppTheme.alertInk,
      _ => scheme.onSurfaceVariant,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: ink),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
      ),
      child: Text(
        status.headline,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: ink,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A label and a value on one line, for the quantity rows that this whole app
/// exists to show side by side.
class FactRow extends StatelessWidget {
  const FactRow(
    this.label,
    this.value, {
    this.strong = false,
    this.ink,
    super.key,
  });

  final String label;
  final String value;
  final bool strong;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: (strong ? text.titleMedium : text.bodyMedium)?.copyWith(
                color: ink,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A heading above a group of cards.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// An ISO date, which is the only date format that cannot be misread between
/// India, the Philippines and a spreadsheet.
String isoDate(DateTime? at) {
  if (at == null) return 'not stated';
  final local = at.toLocal();
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '${local.year}-$m-$d';
}

/// An ISO date and time, for the recording stamp.
String isoDateTime(DateTime at) {
  final local = at.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${isoDate(local)} $hh:$mm';
}

/// Puts [text] on the clipboard and says so. The only way data leaves this
/// app: the operator pastes it somewhere themselves.
Future<void> copyOut(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('$what copied. Paste it where you want it.')),
  );
}
