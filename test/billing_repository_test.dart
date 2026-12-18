import 'package:bangle_stock/db/billing_repository.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/models/box_inventory.dart';
import 'package:bangle_stock/models/shop_profile.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/screens/staff/add_edit_screen.dart';
import 'package:bangle_stock/widgets/bangle_card.dart';
import 'package:bangle_stock/widgets/box_contents_editor.dart';
import 'package:material_ui/material_ui.dart';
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

  test('bundle size mix stays at 20 boxes and repeats per bundle', () {
    final controller = BundleContentsController(size: "2'4")..bundles = 3;
    expect(controller.validate(), isNull);
    controller.addRow();
    expect(controller.boxesPerBundle, 20);
    expect(
        controller.validate(), 'Each size can only appear once in the bundle.');
    controller.change(() {
      controller.rows[0].boxes = 12;
      controller.rows[1]
        ..size = "2'6"
        ..boxes = 8;
    });

    expect(controller.validate(), isNull);
    expect(
      controller
          .toVariants('Red')
          .fold<int>(0, (total, variant) => total + variant.boxesPerBundle),
      20,
    );
    expect(controller.toVariants('Red').map((variant) => variant.color),
        everyElement('Red'));
    controller.change(() => controller.rows[1].boxes = 7);
    expect(controller.validate(), contains('exactly 20 boxes'));
    controller.dispose();
  });

  testWidgets('stock form exposes the separate 20-box bundle option',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: STTheme.light,
        home: const AddEditScreen(),
      ),
    );
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('20-box bundle'));
    await tester.tap(find.text('20-box bundle'));
    await tester.pumpAndSettle();

    expect(find.text('Colour for all 20 boxes'), findsOneWidget);
    expect(find.text('Size mix in each 20-box bundle'), findsOneWidget);
    expect(find.text('20 / 20 boxes per bundle'), findsOneWidget);
    expect(find.text('How many bundles did you receive?'), findsOneWidget);
  });

  testWidgets('bundle stock card shows the remaining size mix', (tester) async {
    const inventory = BoxInventory(
      id: 'bundle-card',
      bangleId: 1,
      sealedBoxes: 1,
      configured: true,
      isBundle: true,
      variants: [
        BoxVariant(color: 'Red', size: "2'4", setsPerBox: 0, boxesPerBundle: 5),
        BoxVariant(color: 'Red', size: "2'6", setsPerBox: 0, boxesPerBundle: 8),
        BoxVariant(color: 'Red', size: "2'8", setsPerBox: 0, boxesPerBundle: 7),
      ],
      openBoxes: [
        OpenStockBox(
          id: 'opened',
          contents: [
            BoxVariant(
                color: 'Red', size: "2'4", setsPerBox: 0, remainingSets: 4),
            BoxVariant(
                color: 'Red', size: "2'6", setsPerBox: 0, remainingSets: 8),
            BoxVariant(
                color: 'Red', size: "2'8", setsPerBox: 0, remainingSets: 7),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: STTheme.light,
        home: Scaffold(
          body: BangleCard(
            bangle: Bangle(
              imagePath: '',
              description: 'Red bundle',
              color: 'Red',
              size: 'Bundle of 20',
              sets: 39,
              boxes: 1,
            ),
            boxInventory: inventory,
          ),
        ),
      ),
    );

    await tester.tap(find.byType(BangleCard));
    await tester.pump();
    expect(find.text('Sealed bundles: 1 · Open bundles: 1'), findsOneWidget);
    expect(find.text('Boxes in each sealed bundle'), findsOneWidget);
    expect(find.text("5 × Red 2'4 boxes"), findsOneWidget);
    expect(find.text('Open bundle 1'), findsOneWidget);
    expect(find.text("4 × Red 2'4 boxes left"), findsOneWidget);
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

  test('staff can add a loose whole-box variant without forming a bundle', () async {
    final helper = DbHelper.instance;
    final id = await helper.createBoxInventory(
      cover: Bangle(imagePath: '', description: 'Whole boxes', color: 'Red', size: "2'4"),
      sealedBoxes: 0,
      wholeOnly: true,
      variants: const [BoxVariant(color: 'Red', size: "2'4", setsPerBox: 0, boxesPerBundle: 3)],
    );
    final inventory = await helper.adjustBoxStock(
      bangleId: id, action: 'add_set', color: 'Orange', size: "2'6",
    );
    final added = inventory.variants.singleWhere((v) => v.color == 'Orange');
    expect(inventory.isWholeOnly, isTrue);
    expect(inventory.sealedBoxes, 0);
    expect(inventory.remainingFor(added), 1);
    expect(added.size, "2'6");
    expect((await helper.getStockItem(id))?.sets, 4);
    final renamed = await helper.renameBoxVariant(id, added, 'Blue', "2'8");
    expect(renamed.remainingFor(renamed.variants.singleWhere(
        (variant) => variant.color == 'Blue' && variant.size == "2'8")), 1);
    expect(renamed.sealedBoxes, 0);
    expect((await helper.getStockItem(id))?.sets, 4);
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

  test('bundle stock sells single boxes and complete bundles by size mix',
      () async {
    const mix = [
      BoxVariant(color: 'Red', size: "2'4", setsPerBox: 0, boxesPerBundle: 5),
      BoxVariant(color: 'Red', size: "2'6", setsPerBox: 0, boxesPerBundle: 8),
      BoxVariant(color: 'Red', size: "2'8", setsPerBox: 0, boxesPerBundle: 7),
    ];
    final stockId = await DbHelper.instance.createBoxInventory(
      cover: Bangle(
        imagePath: '',
        description: 'Red 20-box bundle',
        color: 'Red',
        size: 'Bundle of 20',
      ),
      sealedBoxes: 2,
      variants: mix,
      isBundle: true,
    );
    final inventory = (await DbHelper.instance.getBoxInventory(stockId))!;
    expect(inventory.isBundle, isTrue);
    expect(inventory.availableFor(mix[0]), 10);
    expect(inventory.availableFor(mix[1]), 16);
    expect(inventory.availableFor(mix[2]), 14);
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Bundle buyer ${DateTime.now().microsecondsSinceEpoch}',
    );

    await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      items: [
        {
          'bangle_id': stockId,
          'box_inventory_id': inventory.id,
          'sale_mode': 'loose',
          'color': 'Red',
          'size': "2'4",
          'quantity': 1,
          'unit_price': 10,
        },
      ],
    );
    var afterSingle = (await DbHelper.instance.getBoxInventory(stockId))!;
    expect(afterSingle.sealedBoxes, 1);
    expect(afterSingle.totalOpenBoxes, 1);
    expect(afterSingle.availableFor(mix[0]), 9);
    expect(
        afterSingle.openBoxes.single.contents
            .firstWhere((variant) => variant.size == "2'4")
            .remainingSets,
        4);
    expect((await DbHelper.instance.getStockItem(stockId))?.sets, 39);

    await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      items: [
        {
          'bangle_id': stockId,
          'box_inventory_id': afterSingle.id,
          'sale_mode': 'box',
          'quantity': 1,
          'unit_price': 200,
        },
      ],
    );
    final afterBundle = (await DbHelper.instance.getBoxInventory(stockId))!;
    expect(afterBundle.sealedBoxes, 0);
    expect(afterBundle.totalOpenBoxes, 1);
    expect((await DbHelper.instance.getStockItem(stockId))?.sets, 19);
    expect((await DbHelper.instance.getStockItem(stockId))?.boxes, 0);
  });

  test('bundle stock creation rejects a size mix that is not 20 boxes',
      () async {
    await expectLater(
      DbHelper.instance.createBoxInventory(
        cover: Bangle(
          imagePath: '',
          description: 'Invalid bundle',
          color: 'Red',
          size: 'Bundle of 20',
        ),
        sealedBoxes: 1,
        variants: const [
          BoxVariant(
              color: 'Red', size: "2'4", setsPerBox: 0, boxesPerBundle: 19),
        ],
        isBundle: true,
      ),
      throwsArgumentError,
    );
  });
}
