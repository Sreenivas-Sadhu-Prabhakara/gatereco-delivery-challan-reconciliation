import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatereco/data/book_repository.dart';
import 'package:gatereco/data/book_store.dart';
import 'package:gatereco/domain/quantity.dart';
import 'package:gatereco/domain/reconcile.dart';
import 'package:gatereco/main.dart';
import 'package:gatereco/ui/home_screen.dart';
import 'package:gatereco/ui/orders_screen.dart';

/// These run the real widget tree over a book held in memory, so they cover
/// the rules that cannot be unit-tested: that the form refuses before it
/// saves, that a delivery with no order link shouts on the gate screen, and
/// that a line nobody has written up never shows a quantity.
///
/// `BookRepository.unavailable()` keeps the test off the storage plugin; the
/// store, the screens and the arithmetic are the real ones.
Future<BookStore> pumpApp(WidgetTester tester) async {
  // A tall viewport so the lazy list builds every row the assertions read.
  tester.view.physicalSize = const Size(420, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final store = BookStore(BookRepository.unavailable());
  await tester.pumpWidget(GateRecoApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

/// Finders are scoped to one screen because the shell keeps all four tabs in
/// the tree at once.
Finder inGate(Finder matching) =>
    find.descendant(of: find.byType(GateScreen), matching: matching);

Finder inOrders(Finder matching) =>
    find.descendant(of: find.byType(OrdersScreen), matching: matching);

Future<void> tapButton(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> addOrderAndLine(WidgetTester tester) async {
  await openTab(tester, 'Orders');
  await tapButton(
    tester,
    inOrders(find.widgetWithText(FilledButton, 'Add a purchase order')),
  );

  await tester.enterText(find.widgetWithText(TextField, 'PO number'), 'PO-1');
  await tester.enterText(
    find.widgetWithText(TextField, 'Supplier'),
    'Shree Traders',
  );
  await tester.pumpAndSettle();
  await tapButton(tester, find.widgetWithText(FilledButton, 'Add the order'));

  await tapButton(
    tester,
    inOrders(find.widgetWithText(OutlinedButton, 'Add a line to PO PO-1')),
  );
  await tester.enterText(
    find.widgetWithText(TextField, 'Material'),
    'OPC 53 cement',
  );
  await tester.enterText(
    find.widgetWithText(TextField, 'Ordered quantity, bag'),
    '200',
  );
  await tester.pumpAndSettle();
  await tapButton(tester, find.widgetWithText(FilledButton, 'Add the line'));
}

/// Fills the gate receipt form that is already on screen and saves it.
Future<void> fillReceipt(
  WidgetTester tester, {
  required String challan,
  required String received,
  String rejected = '0',
  String? poLineLabel,
  String material = '',
}) async {
  if (poLineLabel != null) {
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(poLineLabel).last);
    await tester.pumpAndSettle();
  }
  await tester.enterText(
    find.widgetWithText(TextField, 'Challan number'),
    challan,
  );
  if (material.isNotEmpty) {
    await tester.enterText(
      find.widgetWithText(TextField, 'Material'),
      material,
    );
  }
  await tester.enterText(
    find.widgetWithText(TextField, 'Received (counted off the vehicle), bag'),
    received,
  );
  await tester.enterText(
    find.widgetWithText(TextField, 'Rejected and sent back, bag'),
    rejected,
  );
  await tester.pumpAndSettle();
  await tapButton(
    tester,
    find.widgetWithText(FilledButton, 'Append to the gate register'),
  );
}

void main() {
  testWidgets('an empty book says what it does not know', (tester) async {
    await pumpApp(tester);

    expect(find.text('GateReco'), findsOneWidget);
    expect(
      inGate(find.textContaining('Nothing has been accepted into stock yet')),
      findsOneWidget,
    );
    expect(
      inGate(find.text('No mismatch on any order line that has a challan.')),
      findsOneWidget,
    );
    expect(
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
      findsOneWidget,
    );
  });

  testWidgets('an order line with no challan never shows a quantity', (
    tester,
  ) async {
    await pumpApp(tester);
    await addOrderAndLine(tester);

    expect(inOrders(find.text('PO PO-1')), findsOneWidget);
    expect(
      inOrders(find.textContaining('Ordered 200 bag   accepted not recorded')),
      findsOneWidget,
    );
    expect(inOrders(find.text('No challan recorded')), findsOneWidget);

    await openTab(tester, 'Gate');
    expect(
      inGate(find.text('1 order lines have no challan recorded')),
      findsOneWidget,
    );
    expect(
      inGate(
        find.textContaining(
          'not the same as nothing having been '
          'delivered',
        ),
      ),
      findsOneWidget,
    );
    expect(
      inGate(find.text('Ordered 200 bag, received: not recorded')),
      findsOneWidget,
    );
  });

  testWidgets('nothing reaches the register until the form is complete', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addOrderAndLine(tester);
    await openTab(tester, 'Gate');
    await tapButton(
      tester,
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
    );

    expect(find.text('Record a gate receipt'), findsWidgets);
    final save = find.widgetWithText(
      FilledButton,
      'Append to the gate register',
    );
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(
      find.textContaining('Write the received quantity as digits'),
      findsOneWidget,
    );

    // Rejected larger than received is refused, and says both numbers.
    await tester.enterText(
      find.widgetWithText(TextField, 'Received (counted off the vehicle), bag'),
      '50',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Rejected and sent back, bag'),
      '60',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Rejected 60 bag cannot be more than received '
        '50 bag',
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(store.book.register, isEmpty);
  });

  testWidgets('a partial reject keeps the three quantities apart', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await addOrderAndLine(tester);
    await openTab(tester, 'Gate');
    await tapButton(
      tester,
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
    );
    await fillReceipt(
      tester,
      challan: 'DC-1',
      received: '200',
      rejected: '15',
      poLineLabel: 'PO PO-1: OPC 53 cement, 200 bag',
    );

    final entry = store.book.register.single;
    expect(entry.receivedMilli, 200 * milliPerUnit);
    expect(entry.rejectedMilli, 15 * milliPerUnit);
    expect(entry.acceptedMilli, 185 * milliPerUnit);
    expect(entry.hasPoLink, isTrue);
    expect(store.review.chain.isIntact, isTrue);

    final reco = store.review.lines.single;
    expect(reco.status, DeliveryStatus.shortAfterRejection);

    expect(inGate(find.text('Short after rejection')), findsOneWidget);
    expect(inGate(find.text('185 bag')), findsWidgets);
    expect(
      inGate(find.text('Ordered 200 bag, received 200 bag, accepted 185 bag')),
      findsOneWidget,
    );
  });

  testWidgets('a challan with no PO linked shouts and stays out of stock', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await openTab(tester, 'Gate');
    await tapButton(
      tester,
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
    );
    await fillReceipt(
      tester,
      challan: 'DC-77',
      received: '50',
      material: 'OPC 53 cement',
    );

    expect(store.book.register, hasLength(1));
    expect(store.book.register.single.hasPoLink, isFalse);
    expect(store.review.stock, isEmpty, reason: 'never silently into stock');
    expect(store.review.unlinked, hasLength(1));

    expect(
      inGate(find.text('Received, but NOT in site stock')),
      findsOneWidget,
    );
    expect(inGate(find.textContaining('no PO linked')), findsOneWidget);
    expect(
      inGate(
        find.widgetWithText(OutlinedButton, 'Append a correction to row 1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a correction is appended, and the original stays', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await openTab(tester, 'Gate');
    await tapButton(
      tester,
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
    );
    await fillReceipt(
      tester,
      challan: 'DC-77',
      received: '50',
      material: 'OPC 53 cement',
    );

    await tapButton(
      tester,
      inGate(
        find.widgetWithText(OutlinedButton, 'Append a correction to row 1'),
      ),
    );
    expect(find.text('Correct register row 1'), findsOneWidget);
    expect(
      find.text('This writes a correction, it does not edit'),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Received (counted off the vehicle), bag'),
      '45',
    );
    await tester.pumpAndSettle();
    await tapButton(
      tester,
      find.widgetWithText(FilledButton, 'Append the correction'),
    );

    expect(store.book.register, hasLength(2), reason: 'nothing is replaced');
    expect(store.book.register.last.supersedesId, store.book.register.first.id);
    expect(store.review.chain.isIntact, isTrue);
    expect(store.review.unlinked.single.entry.receivedMilli, 45 * milliPerUnit);
  });

  testWidgets('the register screen shows the chain and the seal', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await openTab(tester, 'Gate');
    await tapButton(
      tester,
      inGate(find.widgetWithText(FilledButton, 'Record a gate receipt')),
    );
    await fillReceipt(
      tester,
      challan: 'DC-1',
      received: '50',
      material: 'OPC 53 cement',
    );

    await openTab(tester, 'Register');
    expect(find.text('Chain intact across 1 rows'), findsOneWidget);
    expect(find.text('Seal'), findsOneWidget);
    expect(find.textContaining(store.book.register.single.hash), findsWidgets);
    expect(find.text('Row 1: gate receipt'), findsOneWidget);
    expect(find.text('NO PO LINKED - not in stock'), findsOneWidget);
  });

  testWidgets('settings refuse to check an e-way shape until confirmed', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await openTab(tester, 'Settings');

    expect(find.text('Not confirmed - no shape is checked'), findsOneWidget);
    expect(find.textContaining('Rule 138'), findsOneWidget);

    await tapButton(
      tester,
      find.widgetWithText(
        FilledButton,
        'I have checked the current rules: confirm',
      ),
    );
    expect(store.book.rules.ewayDigitsConfirmed, isTrue);
    expect(store.book.rules.ewayBillDigits, 12);
    await tester.pumpAndSettle();
    expect(find.text('Confirmed by you: 12 digits'), findsOneWidget);
  });
}
