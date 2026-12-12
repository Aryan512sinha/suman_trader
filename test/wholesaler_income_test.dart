import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/db/billing_repository.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/models/wholesaler.dart';
import 'package:bangle_stock/screens/admin/admin_income_screen.dart';
import 'package:bangle_stock/screens/admin/admin_wholesalers_screen.dart';
import 'package:bangle_stock/services/billing_calculations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'wholesaler_income_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
  });

  setUp(() async {
    db = await DbHelper.instance.db;
    await db.delete('payments');
    await db.delete('local_bill_items');
    await db.delete('local_bills');
    await db.delete('bill_customers');
    await db.delete('wholesalers');
  });

  test('saving and editing expected pay date marks wholesaler dirty', () async {
    final date = DateTime(2026, 12, 30).millisecondsSinceEpoch;
    final id = await DbHelper.instance.saveWholesaler(
      name: 'Test Wholesale',
      expectedPayDate: date,
    );

    await DbHelper.instance.setWholesalerExpectedPayDate(
      wholesalerId: id,
      expectedPayDate: date + const Duration(days: 1).inMilliseconds,
    );
    final row =
        (await db.query('wholesalers', where: 'id = ?', whereArgs: [id]))
            .single;

    expect(
      row['expected_pay_date'],
      date + const Duration(days: 1).inMilliseconds,
    );
    expect(row['is_dirty'], 1);
  });

  test('recording a payment persists amount, mode, and received date',
      () async {
    final wholesalerId = await DbHelper.instance.saveWholesaler(
      name: 'Payment Test',
    );
    final paidOn = DateTime(2026, 11, 30).millisecondsSinceEpoch;

    final paymentId = await DbHelper.instance.recordWholesalerPayment(
      wholesalerId: wholesalerId,
      amount: 1250,
      mode: 'online',
      paidOn: paidOn,
      note: 'Transfer',
    );
    final payment =
        (await db.query('payments', where: 'id = ?', whereArgs: [paymentId]))
            .single;

    expect(payment['amount'], 1250);
    expect(payment['mode'], 'online');
    expect(payment['paid_on'], paidOn);
    expect(payment['is_dirty'], 1);
  });

  test('due, paid, and overdue calculations include recorded payments', () {
    final totals = calculateWholesalerTotals(
      bills: [
        {'id': 1, 'total': 100},
      ],
      payments: [
        {'bill_id': 1, 'amount': 20},
        {'amount': 30},
      ],
    );

    expect(totals.paid, 50);
    expect(totals.due, 50);
    expect(
      isWholesalerOverdue(
        expectedPayDate: DateTime(2026, 11, 29).millisecondsSinceEpoch,
        due: totals.due,
        now: DateTime(2026, 11, 30),
      ),
      isTrue,
    );
    expect(
      isWholesalerOverdue(
        expectedPayDate: DateTime(2026, 11, 29).millisecondsSinceEpoch,
        due: 0,
        now: DateTime(2026, 11, 30),
      ),
      isFalse,
    );
  });

  Future<int> createBill({
    double paid = 0,
    double discount = 0,
    String mode = defaultPaymentMode,
    String instant = '2026-12-10T10:00:00+05:30',
  }) async {
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Income customer',
    );
    final stockId = await DbHelper.instance.insert(Bangle(
      imagePath: '',
      description: '',
      color: 'Red',
      size: '2.4',
      sets: 1,
    ));
    return DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      createdAt: DateTime.parse(instant),
      paidAmount: paid,
      discountPercent: discount,
      paymentMode: mode,
      items: [
        {'bangle_id': stockId, 'sets': 1, 'boxes': 0, 'unit_price': 10000}
      ],
    );
  }

  Future<IncomeTotals> income(DateTime date, IncomePeriod period) async =>
      calculateIncomeTotals(
        payments: await DbHelper.instance.getIncomePayments(),
        selected: date,
        period: period,
      );

  Future<void> expectIncome(DateTime date, IncomePeriod period,
      {double cash = 0, double online = 0}) async {
    final totals = await DbHelper.instance.getIncomeTotals(date, period);
    final reference = await income(date, period);
    expect(totals.cash, reference.cash);
    expect(totals.online, reference.online);
    expect(totals.cash, cash);
    expect(totals.online, online);
    expect(totals.total, cash + online);
  }

  Future<int> pay(int billId, double amount, String instant,
      {String? mode}) async {
    final bill = await BillingRepository().getBill(billId);
    final paidOn = DateTime.parse(instant).millisecondsSinceEpoch;
    final wholesalerId = bill!['wholesaler_id'] as int;
    if (mode == null) {
      return DbHelper.instance.recordWholesalerPayment(
        wholesalerId: wholesalerId,
        billId: billId,
        amount: amount,
        paidOn: paidOn,
      );
    }
    return DbHelper.instance.recordWholesalerPayment(
      wholesalerId: wholesalerId,
      billId: billId,
      amount: amount,
      paidOn: paidOn,
      mode: mode,
    );
  }

  test('full, partial and discounted upfront receipts count once', () async {
    final date = DateTime(2026, 12, 10);
    await createBill(paid: 10000, mode: 'online');
    for (final period in IncomePeriod.values) {
      await expectIncome(date, period, online: 10000);
    }
    final partial = await createBill(paid: 3000);
    expect((await BillingRepository().getBill(partial))!['due_amount'], 7000);
    await expectIncome(date, IncomePeriod.day, cash: 3000, online: 10000);

    final discounted = await createBill(discount: 5, paid: 9500);
    final bill = (await BillingRepository().getBill(discounted))!;
    expect(bill['subtotal'], 10000);
    expect(bill['total'], 9500);
    expect(bill['due_amount'], 0);
    for (final period in IncomePeriod.values) {
      await expectIncome(date, period, cash: 12500, online: 10000);
    }
  });

  test('full due contributes nothing until split payments arrive', () async {
    final billId = await createBill();
    final billDate = DateTime(2026, 12, 10);
    final initial = (await BillingRepository().getBill(billId))!;
    final wholesalerId = initial['wholesaler_id'] as int;
    expect(
        (await DbHelper.instance.getOutstandingWholesalerBills(wholesalerId))
            .single['remaining_due'],
        10000);
    await expectIncome(billDate, IncomePeriod.day);
    await pay(billId, 4000, '2026-12-15T10:00:00+05:30');
    expect((await BillingRepository().getBill(billId))!['due_amount'], 6000);
    await pay(billId, 6000, '2027-01-02T10:00:00+05:30', mode: 'online');
    expect((await BillingRepository().getBill(billId))!['due_amount'], 0);
    expect(await DbHelper.instance.getOutstandingWholesalerBills(wholesalerId),
        isEmpty);
    await expectIncome(billDate, IncomePeriod.day);
    await expectIncome(DateTime(2026, 12, 15), IncomePeriod.day, cash: 4000);
    await expectIncome(DateTime(2027, 1, 2), IncomePeriod.day, online: 6000);
    for (final period in [IncomePeriod.month, IncomePeriod.year]) {
      await expectIncome(billDate, period, cash: 4000);
      await expectIncome(DateTime(2027, 1), period, online: 6000);
    }
  });

  test('Kolkata midnight buckets receipts and tracks edits and tombstones',
      () async {
    final billId = await createBill(paid: 3000);
    final december = DateTime(2026, 12, 31);
    final january = DateTime(2027, 1, 1);
    final paymentId =
        await pay(billId, 4000, '2026-12-31T23:30:00+05:30', mode: 'online');
    await pay(billId, 3000, '2027-01-01T00:10:00+05:30');
    await expectIncome(december, IncomePeriod.day, online: 4000);
    await expectIncome(december, IncomePeriod.month, cash: 3000, online: 4000);
    await expectIncome(january, IncomePeriod.day, cash: 3000);
    await expectIncome(january, IncomePeriod.month, cash: 3000);
    expect(kolkataMidnight(january),
        DateTime.utc(2026, 12, 31, 18, 30).millisecondsSinceEpoch);

    await db.update(
        'payments',
        {
          'amount': 2200,
          'mode': 'cash',
          'paid_on': kolkataMidnight(january),
        },
        where: 'id = ?',
        whereArgs: [paymentId]);
    await expectIncome(december, IncomePeriod.day);
    await expectIncome(january, IncomePeriod.day, cash: 5200);
    await db.update('payments', {'deleted_at': kolkataMidnight(january)},
        where: 'id = ?', whereArgs: [paymentId]);
    await expectIncome(january, IncomePeriod.day, cash: 3000);
    expect((await BillingRepository().getBill(billId))!['due_amount'], 4000);

    await db.update('local_bills', {'deleted_at': kolkataMidnight(january)},
        where: 'id = ?', whereArgs: [billId]);
    for (final period in IncomePeriod.values) {
      await expectIncome(december, period);
      await expectIncome(january, period);
    }
  });

  test('year combines payments made in different months of the same year',
      () async {
    final billId = await createBill(instant: '2026-11-10T10:00:00+05:30');
    await pay(billId, 6000, '2026-11-30T10:00:00+05:30', mode: 'online');
    await pay(billId, 4000, '2026-12-15T10:00:00+05:30');
    await expectIncome(DateTime(2026), IncomePeriod.year,
        cash: 4000, online: 6000);
  });

  test('opening due persists on create and edit and is settled by receipts',
      () async {
    final helper = DbHelper.instance;
    final billId = await createBill(paid: 3000);
    final id =
        (await BillingRepository().getBill(billId))!['wholesaler_id'] as int;
    await helper.saveWholesaler(
        id: id, name: 'Income customer', openingDue: 500.25);
    final saved = (await db.query('wholesalers')).single;
    expect(Wholesaler.fromMap(saved).toMap()['opening_due'], 500.25);
    expect(await helper.getOutstandingWholesalerDue(), 7500.25);
    await pay(billId, 7000, '2026-12-11T11:00:00+05:30');
    await helper.recordWholesalerPayment(
        wholesalerId: id,
        amount: 500.26,
        paidOn: kolkataMidnight(DateTime(2026, 12, 12)));
    expect(await helper.getOutstandingWholesalerDue(), 0);
    await expectIncome(DateTime(2026, 12, 10), IncomePeriod.day, cash: 3000);
    final added =
        await helper.saveWholesaler(name: 'New balance', openingDue: 12.35);
    await helper.saveWholesaler(id: added, name: 'Renamed balance');
    expect(await helper.getOutstandingWholesalerDue(), 12.35);
    final defaultId = await helper.saveWholesaler(name: 'No balance');
    expect(
        (await db.query('wholesalers', where: 'id = ?', whereArgs: [defaultId]))
            .single['opening_due'],
        0);
    await expectLater(helper.saveWholesaler(name: 'Invalid', openingDue: 2.345),
        throwsArgumentError);
  });

  testWidgets('Income reloads received amounts when its tab becomes active',
      (tester) async {
    Widget screen(bool active) => MaterialApp(
          theme: STTheme.light,
          home: AdminIncomeScreen(active: active),
        );

    await tester.runAsync(() async {
      await DbHelper.instance
          .saveWholesaler(name: 'Opening only', openingDue: 125.75);
      await tester.pumpWidget(screen(true));
      await DbHelper.instance.getIncomePayments();
      await DbHelper.instance.getOutstandingWholesalerDue();
      await tester.pumpAndSettle();
    });
    expect(find.text('No income for this period'), findsOneWidget);
    expect(find.text('Outstanding due'), findsOneWidget);
    expect(find.text('₹125.75'), findsOneWidget);

    await tester.pumpWidget(screen(false));
    await tester.runAsync(() async {
      final receiptDate = DateTime.now().toIso8601String();
      await createBill(paid: 9500, discount: 5, instant: receiptDate);
      await createBill(paid: 10000, instant: receiptDate);
      await tester.pumpWidget(screen(true));
      await DbHelper.instance.getIncomePayments();
      await DbHelper.instance.getOutstandingWholesalerDue();
      await tester.pumpAndSettle();
    });
    expect(find.text('₹19,500.00'), findsWidgets);
  });

  testWidgets('wholesaler forms keep actions visible above the keyboard',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 620);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.runAsync(() async {
      await DbHelper.instance
          .saveWholesaler(name: 'Existing shop', openingDue: 45.67);
      await tester.pumpWidget(MaterialApp(
        theme: STTheme.light,
        home: const AdminWholesalersScreen(),
      ));
      for (var i = 0;
          i < 100 && find.text('Existing shop').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      expect(find.text('Existing shop'), findsOneWidget);
    });

    final dueField = find.widgetWithText(TextField, 'Due amount (₹)');
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.tap(find.text('Add wholesaler'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tester.ensureVisible(dueField);
    await tester.enterText(dueField, '1.234');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('up to 2 decimal places'), findsOneWidget);
    expect(save.hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Existing shop'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(dueField).controller!.text, '45.67');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Record payment'));
      for (var i = 0; i < 100 && find.text('Cancel').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    });
    expect(find.text('Due: ₹45.67'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
