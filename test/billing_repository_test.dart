import 'package:bangle_stock/db/billing_repository.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/models/box_inventory.dart';
import 'package:bangle_stock/models/shop_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'billing_repository_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
  });

  test('existing shop profile table is upgraded to save email', () async {
    final db = await DbHelper.instance.db;
    await db.execute('''
      CREATE TABLE shop_profile(
        id INTEGER PRIMARY KEY CHECK (id = 1),
        shop_name TEXT NOT NULL,
        address TEXT,
        phone TEXT,
        gst_no TEXT,
        footer_note TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');

    final repository = BillingRepository();
    const profile = ShopProfile(
      shopName: 'SUMAN TRADERS',
      email: 'sumantrader12@gmail.com',
    );
    await repository.saveShopProfile(profile);

    expect((await repository.getShopProfile())?.email, profile.email);
  });

  test('deleting a bill restores stock and removes its income receipt',
      () async {
    final db = await DbHelper.instance.db;
    final stockId = await DbHelper.instance.insert(Bangle(
      imagePath: '',
      description: 'Delete test stock',
      color: 'Red',
      size: "2'4",
      sets: 4,
      boxes: 1,
    ));
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Delete test ${DateTime.now().microsecondsSinceEpoch}',
    );
    final billId = await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      paidAmount: 25,
      items: [
        {
          'bangle_id': stockId,
          'sets': 2,
          'boxes': 1,
          'unit_price': 50,
        },
      ],
    );
    final before = await DbHelper.instance.getIncomePayments();
    expect(before.where((row) => row['bill_id'] == billId), hasLength(1));

    await BillingRepository().deleteBill(billId);

    final restored = await DbHelper.instance.getStockItem(stockId);
    expect(restored?.sets, 4);
    expect(restored?.boxes, 1);
    expect(await BillingRepository().getBill(billId), isNull);
    expect(
      (await DbHelper.instance.getIncomePayments())
          .where((row) => row['bill_id'] == billId),
      isEmpty,
    );
    final paymentRows = await db.query(
      'payments',
      where: 'bill_id = ?',
      whereArgs: [billId],
    );
    expect(paymentRows.single['deleted_at'], isNotNull);
    final billRows = await db.query(
      'local_bills',
      where: 'id = ?',
      whereArgs: [billId],
    );
    expect(billRows.single['deleted_at'], isNotNull);
    final stockRemoteId = await DbHelper.instance.getRemoteId(stockId);
    final stockDeltas = await db.query(
      'outbox',
      where: 'remote_id = ?',
      whereArgs: [stockRemoteId],
    );
    expect(
      stockDeltas.fold<int>(
          0, (total, row) => total + (row['delta_sets'] as int)),
      0,
    );
    expect(
      stockDeltas.fold<int>(
          0, (total, row) => total + (row['delta_boxes'] as int)),
      0,
    );
  });

  test('deleting a box bill restores its variant and cancels pending sale sync',
      () async {
    const variant = BoxVariant(color: 'Red', size: "2'4", setsPerBox: 3);
    final stockId = await DbHelper.instance.createBoxInventory(
      cover: Bangle(
        imagePath: '',
        description: 'Delete test box',
        color: 'Other',
        size: "2'4",
      ),
      sealedBoxes: 1,
      variants: [variant],
    );
    final box = (await DbHelper.instance.getBoxInventory(stockId))!;
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'retail',
      name: 'Box delete test ${DateTime.now().microsecondsSinceEpoch}',
    );
    final billId = await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'retail',
      items: [
        {
          'bangle_id': stockId,
          'box_inventory_id': box.id,
          'sale_mode': 'loose',
          'color': variant.color,
          'size': variant.size,
          'quantity': 1,
          'unit_price': 50,
        },
      ],
    );

    final db = await DbHelper.instance.db;
    final pendingSale = await db.query(
      'box_sale_outbox',
      where: 'bill_id = ?',
      whereArgs: [billId],
    );
    expect(pendingSale, hasLength(1));
    await BillingRepository().deleteBill(billId);

    final restoredBox = (await DbHelper.instance.getBoxInventory(stockId))!;
    expect(restoredBox.remainingFor(variant), 3);
    expect(restoredBox.sealedBoxes, 0);
    expect((await DbHelper.instance.getStockItem(stockId))?.sets, 3);
    expect(
      await db.query(
        'box_sale_outbox',
        where: 'bill_id = ?',
        whereArgs: [billId],
      ),
      isEmpty,
    );
    expect(
      (await DbHelper.instance.getIncomePayments())
          .where((row) => row['bill_id'] == billId),
      isEmpty,
    );
  });

  test('box corrections update one open box first and queue sync details',
      () async {
    const red = BoxVariant(color: 'Red', size: "2'4", setsPerBox: 2);
    const green = BoxVariant(color: 'Green', size: "2'6", setsPerBox: 1);
    final stockId = await DbHelper.instance.createBoxInventory(
      cover: Bangle(
        imagePath: '',
        description: 'Correction test box',
        color: 'Multicolour',
        size: red.size,
      ),
      sealedBoxes: 2,
      variants: [red, green],
    );
    final db = await DbHelper.instance.db;

    var inventory = await DbHelper.instance.adjustBoxStock(
      bangleId: stockId,
      action: 'remove_set',
      color: red.color,
      size: red.size,
    );
    expect(inventory.sealedBoxes, 1);
    expect(inventory.totalOpenBoxes, 1);
    expect(inventory.remainingFor(red), 1);
    expect(inventory.remainingFor(green), 1);
    expect((await DbHelper.instance.getStockItem(stockId))?.sets, 5);

    final firstCorrection = (await db.query('box_correction_outbox')).single;
    expect(firstCorrection['action'], 'remove_set');
    expect(firstCorrection['opened_sealed'], 1);
    final openedBoxId = firstCorrection['box_id'];

    inventory = await DbHelper.instance.adjustBoxStock(
      bangleId: stockId,
      action: 'add_set',
      color: red.color,
      size: red.size,
    );
    expect(inventory.remainingFor(red), 2);
    expect(inventory.sealedBoxes, 1);
    final secondCorrection = (await db.query(
      'box_correction_outbox',
      orderBy: 'id DESC',
      limit: 1,
    ))
        .single;
    expect(secondCorrection['opened_sealed'], 0);
    expect(secondCorrection['box_id'], openedBoxId);

    inventory = await DbHelper.instance.adjustBoxStock(
      bangleId: stockId,
      action: 'remove_box',
    );
    expect(inventory.totalOpenBoxes, 0);
    expect(inventory.sealedBoxes, 1);
    expect((await DbHelper.instance.getStockItem(stockId))?.sets, 3);
    expect((await DbHelper.instance.getStockItem(stockId))?.boxes, 1);
  });

  test('whole-box correction removes a sealed box and its recipe sets',
      () async {
    const red = BoxVariant(color: 'Red', size: "2'4", setsPerBox: 2);
    const green = BoxVariant(color: 'Green', size: "2'6", setsPerBox: 1);
    final stockId = await DbHelper.instance.createBoxInventory(
      cover: Bangle(
        imagePath: '',
        description: 'Sealed correction test',
        color: 'Multicolour',
        size: red.size,
      ),
      sealedBoxes: 1,
      variants: [red, green],
    );

    final inventory = await DbHelper.instance.adjustBoxStock(
      bangleId: stockId,
      action: 'remove_box',
    );

    expect(inventory.sealedBoxes, 0);
    expect(inventory.totalOpenBoxes, 0);
    final updated = await DbHelper.instance.getStockItem(stockId);
    expect(updated?.sets, 0);
    expect(updated?.boxes, 0);
  });
}
