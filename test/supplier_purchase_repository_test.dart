import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/db/supplier_purchase_repository.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/screens/admin/admin_supplier_purchases_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  const repository = SupplierPurchaseRepository();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'supplier_purchase_repository_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
  });

  setUp(() async {
    db = await DbHelper.instance.db;
    await db.delete('supplier_purchase_payments');
    await db.delete('supplier_purchases');
  });

  test('purchase records include manual quantity, delivery and initial payment',
      () async {
    final deliveredAt = DateTime(2026, 12, 16).millisecondsSinceEpoch;
    final id = await repository.addPurchase(
      firmName: 'Bangle House',
      location: 'Jaipur',
      phone: '9876543210',
      bangleDescription: 'Blue floral code A12',
      quantity: 24,
      totalAmount: 12500,
      initiallyPaid: 2500,
      paymentMode: 'online',
      deliveredAt: deliveredAt,
    );

    final purchase = (await repository.getPurchases()).single;
    expect(purchase['id'], id);
    expect(purchase['firm_name'], 'Bangle House');
    expect(purchase['location'], 'Jaipur');
    expect(purchase['phone'], '9876543210');
    expect(purchase['bangle_description'], 'Blue floral code A12');
    expect(purchase['quantity'], 24);
    expect(purchase['total_amount'], 12500);
    expect(purchase['paid_amount'], 2500);
    expect(purchase['due_amount'], 10000);
    expect(purchase['delivered_at'], deliveredAt);
    final payment = (await repository.getPaymentHistory(id)).single;
    expect(payment['amount'], 2500);
    expect(payment['mode'], 'online');
  });

  test('reusing and editing a supplier keeps both purchases under one key',
      () async {
    await repository.addPurchase(
      firmName: 'Sandeep Bangles Store',
      bangleDescription: 'First purchase',
      quantity: 10,
      totalAmount: 400000,
      initiallyPaid: 0,
      paymentMode: 'cash',
    );
    final key = SupplierPurchaseRepository.supplierKey(
        (await repository.getPurchases()).single);
    await repository.addPurchase(
      existingSupplierKey: key,
      firmName: 'Sandeep Bangles Store',
      location: 'Jaipur',
      phone: '9876543210',
      bangleDescription: 'Second purchase',
      quantity: 5,
      totalAmount: 50000,
      initiallyPaid: 10000,
      paymentMode: 'online',
    );
    final rows = await repository.getPurchases();
    expect(rows.map(SupplierPurchaseRepository.supplierKey).toSet(), {key});
    expect(rows.map((row) => row['location']), everyElement('Jaipur'));
    expect(rows.map((row) => row['due_amount']), [40000, 400000]);
  });

  test('installments reduce due and cannot overpay', () async {
    final id = await repository.addPurchase(
      firmName: 'Supplier',
      bangleDescription: 'Red glass',
      quantity: 20,
      totalAmount: 1000,
      initiallyPaid: 100,
      paymentMode: 'cash',
    );

    await repository.recordPayment(
      purchaseId: id,
      amount: 350,
      mode: 'online',
      paidOn: DateTime(2026, 12, 17).millisecondsSinceEpoch,
    );
    expect((await repository.getPurchases()).single['due_amount'], 550);
    await expectLater(
      repository.recordPayment(
        purchaseId: id,
        amount: 550.01,
        mode: 'cash',
        paidOn: DateTime.now().millisecondsSinceEpoch,
      ),
      throwsArgumentError,
    );
    expect(await repository.getPaymentHistory(id), hasLength(2));
  });

  test('purchase validation rejects invalid phone and paid-over-total',
      () async {
    await expectLater(
      repository.addPurchase(
        firmName: 'Supplier',
        phone: '123',
        bangleDescription: 'Test',
        quantity: 1,
        totalAmount: 20,
        initiallyPaid: 0,
        paymentMode: 'cash',
      ),
      throwsArgumentError,
    );
    await expectLater(
      repository.addPurchase(
        firmName: 'Supplier',
        bangleDescription: 'Test',
        quantity: 1,
        totalAmount: 20,
        initiallyPaid: 20.01,
        paymentMode: 'cash',
      ),
      throwsArgumentError,
    );
  });

  testWidgets('admin purchases page shows supplier ledger empty state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: STTheme.light,
      home: const AdminSupplierPurchasesScreen(),
    ));
    await tester.runAsync(() async {
      for (var i = 0;
          i < 100 && find.text('No purchases').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });

    expect(find.text('Bangle Purchases'), findsOneWidget);
    expect(find.text('No purchases'), findsOneWidget);
    expect(find.byTooltip('Add purchase'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin can add a purchase while the keyboard is open',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 620);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(MaterialApp(
      theme: STTheme.light,
      home: const AdminSupplierPurchasesScreen(),
    ));
    await tester.runAsync(() async {
      for (var i = 0;
          i < 100 && find.byTooltip('Add purchase').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.tap(find.byTooltip('Add purchase'));
    await tester.pump(const Duration(milliseconds: 300));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pump(const Duration(milliseconds: 300));

    Future<void> enter(String label, String value) async {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await enter('Firm name *', 'Supplier Firm');
    await enter('Bangle description / code *', 'Purple stone code P2');
    await enter('Quantity *', '12');
    await enter('Purchase total (₹) *', '5000');
    final paid = find.widgetWithText(TextField, 'Paid now (₹)');
    await tester.ensureVisible(paid);
    await tester.tap(paid);
    await tester.pump();
    expect(tester.widget<TextField>(paid).controller!.text, isEmpty);
    expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Firm name *'))
            .controller!
            .text,
        'Supplier Firm');
    expect(
        tester
            .widget<TextField>(
                find.widgetWithText(TextField, 'Bangle description / code *'))
            .controller!
            .text,
        'Purple stone code P2');
    final save = find.widgetWithText(FilledButton, 'Save purchase');
    await tester.ensureVisible(save);
    expect(save.hitTestable(), findsOneWidget);
    await tester.tap(save);
    await tester.runAsync(() async {
      for (var i = 0;
          i < 100 && find.text('Add bangle purchase').evaluate().isNotEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
    await tester.runAsync(() async {
      for (var i = 0;
          i < 100 && find.text('Supplier Firm').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    expect(find.text('Add bangle purchase'), findsNothing);
    expect(find.text('Supplier Firm'), findsOneWidget);
    expect(find.textContaining('Total due'), findsOneWidget);
    await tester.tap(find.text('Supplier Firm'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Purple stone code P2 · Qty 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
