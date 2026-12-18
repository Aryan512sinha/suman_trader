import 'dart:async';

import 'package:bangle_stock/constants.dart';
import 'package:bangle_stock/main.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/models/box_inventory.dart';
import 'package:bangle_stock/screens/auth/login_screen.dart';
import 'package:bangle_stock/screens/admin/admin_home_screen.dart';
import 'package:bangle_stock/screens/admin/admin_bill_screen.dart';
import 'package:bangle_stock/screens/staff/add_edit_screen.dart';
import 'package:bangle_stock/screens/staff/home_screen.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/design/st_tokens.dart';
import 'package:bangle_stock/widgets/sync_button.dart';
import 'package:bangle_stock/widgets/bangle_card.dart';
import 'package:bangle_stock/design/st_widgets.dart';
import 'package:bangle_stock/services/bangle_embedding_service.dart';
import 'package:bangle_stock/state/auth_session.dart';
import 'package:bangle_stock/theme/app_theme.dart';
import 'package:bangle_stock/theme/app_colors.dart';
import 'package:bangle_stock/utils/custom_options.dart';
import 'package:bangle_stock/utils/stock_filters.dart';
import 'package:bangle_stock/widgets/sell_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

List<Bangle> _seedItems() => [
      Bangle(
        imagePath: 'red.jpg',
        type: 'Churi',
        description: 'Red set',
        color: 'Red',
        size: kSizes.first,
        unit: kUnits.first,
        quantity: 12,
        createdAt: DateTime(2026, 1, 1),
      ),
      Bangle(
        imagePath: 'blue.jpg',
        type: 'Churi',
        description: 'Blue set',
        color: 'Blue',
        size: kSizes[1],
        unit: kUnits.last,
        quantity: 3,
        createdAt: DateTime(2026, 1, 2),
      ),
      Bangle(
        imagePath: 'gold.jpg',
        type: 'Others',
        description: 'Gold packet',
        color: 'Gold',
        size: kSizes.last,
        unit: kUnits.first,
        quantity: 0,
        createdAt: DateTime(2026, 1, 3),
      ),
    ];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'widget_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
  });

  setUp(() async {
    final db = await DbHelper.instance.db;
    await db.delete('box_correction_outbox');
    await db.delete('box_sale_outbox');
    await db.delete('box_inventory');
    await db.delete('bangles');
    for (final item in _seedItems()) {
      await DbHelper.instance.insert(item);
    }
  });

  test('selling reduces stock by the sold quantity', () async {
    final items = await DbHelper.instance.getAll();
    final item = items.firstWhere((b) => b.description == 'Red set');

    final sold = await commitSale(
      id: item.id!,
      available: item.quantity,
      input: '4',
    );

    expect(sold, 4);
    final after = await DbHelper.instance.getAll();
    expect(
      after.firstWhere((b) => b.id == item.id).quantity,
      item.quantity - 4,
    );
  });

  test('selling more than available is blocked and leaves stock unchanged',
      () async {
    final items = await DbHelper.instance.getAll();
    final item = items.firstWhere((b) => b.description == 'Blue set');

    expect(
      validateSellQuantity('${item.quantity + 1}', item.quantity),
      'Only ${item.quantity} available',
    );
    final sold = await commitSale(
      id: item.id!,
      available: item.quantity,
      input: '${item.quantity + 1}',
    );

    expect(sold, isNull);
    final after = await DbHelper.instance.getAll();
    expect(after.firstWhere((b) => b.id == item.id).quantity, item.quantity);
  });

  test('selling stock removes the requested sets and boxes separately',
      () async {
    final initial = (await DbHelper.instance.getAll())
        .firstWhere((item) => item.description == 'Red set');
    final bangle = initial.copyWith(sets: 4);
    await DbHelper.instance.update(bangle);

    final sold = await commitStockSale(
      id: bangle.id!,
      availableSets: bangle.sets,
      availableBoxes: bangle.boxes,
      setsInput: '2',
      boxesInput: '3',
    );
    final updated = (await DbHelper.instance.getAll())
        .firstWhere((item) => item.id == bangle.id);

    expect(sold?.sets, 2);
    expect(sold?.boxes, 3);
    expect(updated.sets, bangle.sets - 2);
    expect(updated.boxes, bangle.boxes - 3);
  });

  test('creating a bill saves the total and reduces inventory atomically',
      () async {
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Bill flow wholesaler',
    );
    final items = await DbHelper.instance.getAll();
    final initial = items.firstWhere((item) => item.description == 'Red set');
    final bangle = initial.copyWith(sets: 4);
    await DbHelper.instance.update(bangle);

    final billId = await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      discountPercent: 10,
      paidAmount: 20,
      items: [
        {
          'bangle_id': bangle.id!,
          'sets': 2,
          'boxes': 1,
          'unit_price': 25.0,
        },
      ],
    );

    final updated = (await DbHelper.instance.getAll())
        .firstWhere((item) => item.id == bangle.id);
    final billRows = await (await DbHelper.instance.db).query(
      'local_bills',
      where: 'id = ?',
      whereArgs: [billId],
    );
    expect(updated.sets, bangle.sets - 2);
    expect(updated.boxes, bangle.boxes - 1);
    expect(billRows.single['subtotal'], 75.0);
    expect(billRows.single['discount_percent'], 10.0);
    expect(billRows.single['discount_amount'], 7.5);
    expect(billRows.single['total'], 67.5);
    expect(billRows.single['paid_amount'], 20.0);
    expect(billRows.single['due_amount'], 47.5);
  });

  for (final customerType in ['retail', 'wholesaler']) {
    test('$customerType bills deduct three boxed variants and keep line prices',
        () async {
      final helper = DbHelper.instance;
      final customerId = await helper.saveBillCustomer(
          customerType: customerType, name: 'Variant buyer');
      const recipe = [
        BoxVariant(color: 'Red', size: "2'4", setsPerBox: 2),
        BoxVariant(color: 'Blue', size: "2'6", setsPerBox: 3),
        BoxVariant(color: 'Purple', size: "2'8", setsPerBox: 1),
      ];
      final bangleId = await helper.createBoxInventory(
        cover: _seedItems().first,
        sealedBoxes: 1,
        variants: recipe,
      );
      final stock = (await helper.getBoxInventory(bangleId))!;
      Map<String, Object?> line(int variant, int quantity, double price) => {
            'bangle_id': bangleId,
            'box_inventory_id': stock.id,
            'sale_mode': 'loose',
            'color': recipe[variant].color,
            'size': recipe[variant].size,
            'quantity': quantity,
            'unit_price': price,
          };
      Future<int> save(List<Map<String, Object?>> items) => helper.saveBill(
            customerId: customerId,
            customerType: customerType,
            items: items,
          );

      final db = await helper.db;
      final billCount = (await db.query('local_bills')).length;
      await expectLater(save([line(0, 1, 10), line(0, 1, 10)]),
          throwsA(isA<ArgumentError>()));
      await expectLater(
          save([line(0, 1, 10), line(2, 2, 30)]),
          throwsA(isA<StateError>().having(
              (error) => error.message, 'message', contains("Purple · 2'8"))));
      expect((await helper.getBoxInventory(bangleId))!.sealedBoxes, 1);
      expect((await db.query('local_bills')).length, billCount);

      final billId =
          await save([line(0, 1, 10), line(1, 2, 20), line(2, 1, 30)]);
      final bill =
          (await db.query('local_bills', where: 'id = ?', whereArgs: [billId]))
              .single;
      expect(bill['total'], 80);
      final items = await db.query('local_bill_items',
          where: 'bill_id = ?', whereArgs: [billId], orderBy: 'id');
      expect(
          items
              .map((item) => (item['color'], item['size'], item['line_total'])),
          [("Red", "2'4", 10), ("Blue", "2'6", 40), ("Purple", "2'8", 30)]);
      final remaining = (await helper.getBoxInventory(bangleId))!;
      expect(remaining.sealedBoxes, 0);
      expect(recipe.map(remaining.availableFor), [1, 1, 0]);
    });
  }

  testWidgets('one boxed product adds three variant cards in both bill flows',
      (tester) async {
    late Bangle cover;
    await tester.runAsync(() async {
      final helper = DbHelper.instance;
      final id = await helper.createBoxInventory(
        cover: _seedItems().first,
        sealedBoxes: 1,
        variants: const [
          BoxVariant(color: 'Red', size: "2'4", setsPerBox: 2),
          BoxVariant(color: 'Blue', size: "2'6", setsPerBox: 3),
          BoxVariant(color: 'Purple', size: "2'8", setsPerBox: 1),
        ],
      );
      cover = (await helper.getStockItem(id))!;
    });

    for (final flow in ['Wholesaler', 'Retail']) {
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          theme: STTheme.light,
          home: AdminBillScreen(key: ValueKey(flow), initialBangle: cover),
        ));
        for (var i = 0;
            i < 100 &&
                find.text('Add another colour / size').evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      if (flow == 'Retail') {
        await tester.runAsync(() async {
          await tester.tap(find.text('Retail'));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        });
      }
      final addVariant = find.text('Add another colour / size');
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(addVariant);
        await tester.pumpAndSettle();
        await tester.tap(addVariant);
        await tester.pumpAndSettle();
      }
      expect(find.byTooltip('Remove bangle'), findsNWidgets(3));
      for (final label in ["Red · 2'4", "Blue · 2'6", "Purple · 2'8"]) {
        expect(find.text(label), findsWidgets);
      }
      await tester.ensureVisible(addVariant);
      await tester.pumpAndSettle();
      await tester.tap(addVariant);
      await tester.pumpAndSettle();
      expect(find.textContaining('already on this bill'), findsOneWidget);
      expect(find.byTooltip('Remove bangle'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('wholesale bundle can add multiple individual box variants',
      (tester) async {
    await tester.runAsync(() async {
      final helper = DbHelper.instance;
      final id = await helper.createBoxInventory(
        cover: Bangle(imagePath: '', description: 'Bundle variants',
            color: 'Red', size: "2'4"),
        sealedBoxes: 2,
        isBundle: true,
        variants: const [
          BoxVariant(color: 'Red', size: "2'4", setsPerBox: 0, boxesPerBundle: 10),
          BoxVariant(color: 'Red', size: "2'6", setsPerBox: 0, boxesPerBundle: 10),
        ],
      );
      final cover = (await helper.getStockItem(id))!;
      await tester.pumpWidget(MaterialApp(
          theme: STTheme.light, home: AdminBillScreen(initialBangle: cover)));
      for (var i = 0; i < 100 &&
          find.text('Add another colour / size').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Open bundle · single box'), findsOneWidget);
    final add = find.text('Add another colour / size');
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Open bundle · single box'), findsNWidgets(2));
    expect(find.text('Box colour and size'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  test('loose box sale opens a box and preserves its remaining variants',
      () async {
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Box inventory wholesaler',
    );
    final bangleId = await DbHelper.instance.createBoxInventory(
      cover: Bangle(
        imagePath: 'assorted.jpg',
        type: 'Churi',
        description: 'Assorted box',
        color: 'Red',
        size: "2'4",
      ),
      sealedBoxes: 2,
      variants: const [
        BoxVariant(color: 'Red', size: "2'4", setsPerBox: 1),
        BoxVariant(color: 'Blue', size: "2'6", setsPerBox: 2),
      ],
    );
    final inventory = await DbHelper.instance.getBoxInventory(bangleId);
    final looseBill = await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      items: [
        {
          'bangle_id': bangleId,
          'box_inventory_id': inventory!.id,
          'sale_mode': 'loose',
          'quantity': 1,
          'color': 'Red',
          'size': "2'4",
          'sets': 1,
          'boxes': 0,
          'unit_price': 20.0,
        },
      ],
    );

    final opened = await DbHelper.instance.getBoxInventory(bangleId);
    final stock = (await DbHelper.instance.getAll())
        .firstWhere((item) => item.id == bangleId);
    expect(looseBill, greaterThan(0));
    expect(opened!.sealedBoxes, 1);
    expect(opened.totalOpenBoxes, 1);
    expect(opened.openBoxes.single.contents[0].remainingSets, 0);
    expect(opened.openBoxes.single.contents[1].remainingSets, 2);
    expect(stock.sets, 5);
    expect(stock.boxes, 1);

    await expectLater(
      DbHelper.instance.saveBill(
        customerId: customerId,
        customerType: 'wholesaler',
        items: [
          {
            'bangle_id': bangleId,
            'box_inventory_id': opened.id,
            'sale_mode': 'box',
            'quantity': 2,
            'sets': 0,
            'boxes': 2,
            'unit_price': 100.0,
          },
        ],
      ),
      throwsA(isA<StateError>()),
    );
    final unchanged = await DbHelper.instance.getBoxInventory(bangleId);
    expect(unchanged!.sealedBoxes, 1);
    expect(unchanged.totalOpenBoxes, 1);

    await DbHelper.instance.saveBill(
      customerId: customerId,
      customerType: 'wholesaler',
      items: [
        {
          'bangle_id': bangleId,
          'box_inventory_id': unchanged.id,
          'sale_mode': 'box',
          'quantity': 1,
          'sets': 0,
          'boxes': 1,
          'unit_price': 100.0,
        },
      ],
    );
    final afterBoxSale = await DbHelper.instance.getBoxInventory(bangleId);
    final afterBoxStock = (await DbHelper.instance.getAll())
        .firstWhere((item) => item.id == bangleId);
    expect(afterBoxSale!.sealedBoxes, 0);
    expect(afterBoxSale.totalOpenBoxes, 1);
    expect(afterBoxStock.sets, 2);
    expect(afterBoxStock.boxes, 0);
  });

  test('a failed bill does not reduce any stock', () async {
    final customerId = await DbHelper.instance.saveBillCustomer(
      customerType: 'retail',
      name: 'Rollback retailer',
    );
    final items = await DbHelper.instance.getAll();
    final red = items.firstWhere((item) => item.description == 'Red set');
    final blue = items.firstWhere((item) => item.description == 'Blue set');

    await expectLater(
      DbHelper.instance.saveBill(
        customerId: customerId,
        customerType: 'retail',
        items: [
          {'bangle_id': red.id!, 'sets': 0, 'boxes': 2, 'unit_price': 10.0},
          {'bangle_id': blue.id!, 'sets': 99, 'boxes': 0, 'unit_price': 10.0},
        ],
      ),
      throwsA(isA<StateError>()),
    );
    final after = await DbHelper.instance.getAll();
    expect(after.firstWhere((item) => item.id == red.id).sets, red.sets);
    expect(after.firstWhere((item) => item.id == blue.id).boxes, blue.boxes);
  });

  test('retail and wholesale customers have separate dropdown lists', () async {
    await DbHelper.instance.saveBillCustomer(
      customerType: 'wholesaler',
      name: 'Only wholesale customer',
    );
    await DbHelper.instance.saveBillCustomer(
      customerType: 'retail',
      name: 'Only retail customer',
    );

    final wholesalers = await DbHelper.instance.getBillCustomers('wholesaler');
    final retailers = await DbHelper.instance.getBillCustomers('retail');
    final wholesaleNames =
        wholesalers.map((customer) => customer['name']).toList();
    final retailNames = retailers.map((customer) => customer['name']).toList();
    expect(wholesaleNames, contains('Only wholesale customer'));
    expect(wholesaleNames, isNot(contains('Only retail customer')));
    expect(retailNames, contains('Only retail customer'));
    expect(retailNames, isNot(contains('Only wholesale customer')));
  });

  testWidgets('login renders immediately at 1.3x text scale', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(BangleApp(cloudReady: Completer<bool>().future));
    expect(tester.takeException(), isNull);
    expect(find.text('Suman Traders'), findsOneWidget);
  });

  testWidgets('admin opens inventory and can reach themed settings',
      (tester) async {
    AuthSession.instance.login(AppRole.admin);
    addTearDown(AuthSession.instance.logout);

    await tester.runAsync(() async {
      final db = await DbHelper.instance.db;
      await db.insert('profiles_cache', {'id': 'alice-id', 'username': 'alice'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await db.insert('profiles_cache', {'id': 'bob-id', 'username': 'bob'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await db.update('bangles', {'added_by': 'alice-id'},
          where: "color = 'Blue'");
      await db.update('bangles', {'added_by': 'bob-id'},
          where: "color = 'Gold'");
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const AdminHomeScreen(),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: const [Locale('en', 'US')],
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();

    expect(find.text('Inventory'), findsWidgets);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('BANGLE TYPE'), findsOneWidget);
    expect(find.text('All Stock'), findsNothing);
    expect(find.textContaining('Added by alice'), findsOneWidget);
    expect(find.textContaining('Added by bob'), findsOneWidget);
    expect(find.byTooltip('Logout'), findsOneWidget);
    expect(find.byType(AdminBillScreen, skipOffstage: false), findsNothing);
    expect(find.text('Find by photo'), findsOneWidget);
    expect(find.text(kAllTypes), findsOneWidget);
    expect(AppTheme.light.colorScheme.primary, AppColors.darkGreen);

    await tester.fling(find.byType(PageView), const Offset(-550, 0), 1200);
    await tester.pumpAndSettle();
    expect(tester.widget<STBottomNav>(find.byType(STBottomNav)).index, 1);
    expect(find.text('New bill'), findsOneWidget);
    expect(find.byTooltip('Logout'), findsOneWidget);
    final syncIcon = find.descendant(
        of: find.byType(SyncButton), matching: find.byIcon(Icons.sync));
    expect(tester.widget<Icon>(syncIcon).color, STTokens.primary);
    expect(find.text('Choose wholesaler'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.text('Discount %'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Due'), findsOneWidget);

    await tester.tap(find.text('Retail'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('Choose retailer'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Due'), findsNothing);
    expect(find.text('Discount %'), findsNothing);

    await tester.fling(find.byType(PageView), const Offset(550, 0), 1200);
    await tester.pumpAndSettle();
    final pill = find.byKey(const ValueKey('bottom-navigation-pill'));
    final initialPillX = tester.getCenter(pill).dx;
    expect(find.byType(AdminBillScreen, skipOffstage: false), findsOneWidget);
    await tester.tap(find.text('Bill').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(pager.page, inExclusiveRange(0, 1));
    final slidingPillX = tester.getCenter(pill).dx;
    expect(slidingPillX, greaterThan(initialPillX));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pill).dx, greaterThan(slidingPillX));
    expect(find.text('Choose retailer'), findsOneWidget);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.tap(find.text('Inventory').last);
    await tester.pump();
    expect(pager.page, 0);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    expect(find.byType(STSearchField), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Change username'), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
  });

  testWidgets('admin tabs and Staff Home fit at 360 dp with 1.3x text',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    Future<void> flushData() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
          MaterialApp(theme: STTheme.light, home: const AdminHomeScreen()));
    });
    await flushData();
    for (final tab in [
      'Bill',
      'Wholesalers',
      'Purchases',
      'Income',
      'Inventory'
    ]) {
      await tester.runAsync(() async {
        await tester.tap(find.descendant(
            of: find.byType(STBottomNav), matching: find.text(tab)));
        await tester.pump();
      });
      await flushData();
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
          MaterialApp(theme: STTheme.light, home: const HomeScreen()));
    });
    await flushData();
    expect(find.byType(STSummaryStrip), findsOneWidget);
    expect(find.byType(STSearchField), findsOneWidget);
    expect(find.text('Sell'), findsNothing);
    addTearDown(tester.view.resetViewInsets);
    await tester.runAsync(() async {
      await tester.tap(find.text('Add stock'));
      await tester.pump();
    });
    await flushData();
    final notes =
        find.widgetWithText(TextFormField, 'Design, price or notes (optional)');
    await tester.pumpAndSettle();
    final editorScroll = find
        .descendant(
          of: find.byType(AddEditScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(notes, 180, scrollable: editorScroll);
    await tester.pumpAndSettle();
    expect(notes.hitTestable(), findsOneWidget);
    await tester.tap(notes);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    await tester.ensureVisible(notes);
    await tester.pumpAndSettle();
    expect(notes.hitTestable(), findsOneWidget);
    expect(find.text('Save').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('search and colour/size filters return the expected items', () async {
    final items = await DbHelper.instance.getAll();

    final bySearch = filterBangles(
      items,
      search: 'gold',
      color: 'All',
      size: 'All',
    );
    expect(bySearch, hasLength(1));
    expect(bySearch.single.description, 'Gold packet');

    final byFilter = filterBangles(
      items,
      search: '',
      color: 'Blue',
      size: kSizes[1],
    );
    expect(byFilter, hasLength(1));
    expect(byFilter.single.description, 'Blue set');

    final none = filterBangles(
      items,
      search: 'silver',
      color: 'All',
      size: 'All',
    );
    expect(none, isEmpty);
  });

  test('All combines with text, colour and size', () {
    final items = _seedItems()
        .asMap()
        .entries
        .map((entry) => entry.value.copyWith(id: entry.key + 1))
        .toList();
    expect(filterBangles(items, search: '3'), [items[2]]);
    expect(filterBangles(items, search: 'Blue set'), [items[1]]);
    expect(filterBangles(items, type: kAllTypes), items);
    expect(filterBangles(items, type: 'Churi'), items.take(2));
    expect(
        filterBangles(items,
            type: kAllTypes, search: 'red', color: 'Red', size: kSizes.first),
        [items.first]);
    expect(
        filterBangles(items,
            type: kAllTypes, search: 'red', color: 'Blue', size: kSizes.first),
        isEmpty);
    final invalid = Bangle(
        imagePath: '',
        description: '',
        color: 'Red',
        size: kSizes.first,
        type: kAllTypes);
    expect(invalid.toMap, throwsArgumentError);
  });

  testWidgets(
      'staff filters stock by type and the stock form offers real types',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 844));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.binding.setSurfaceSize(null);
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
          MaterialApp(theme: STTheme.light, home: const HomeScreen()));
      await DbHelper.instance.getAll();
      await tester.pump();
    });
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final dropdown = find.byType(DropdownButton<String>);
    expect(tester.widget<DropdownButton<String>>(dropdown).value, kAllTypes);
    expect(tester.widget<DropdownButton<String>>(dropdown).items!.first.value,
        kAllTypes);
    expect(find.widgetWithText(STStockCard, 'Gold'), findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Churi').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(STStockCard, 'Gold'), findsNothing);
    expect(find.widgetWithText(STStockCard, 'Blue'), findsOneWidget);
    expect(find.byTooltip('Switch to grid'), findsNothing);
    expect(find.byTooltip('Switch to list'), findsNothing);
    expect(find.byType(SliverGrid), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Find by photo'));
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.pumpWidget(
          MaterialApp(theme: STTheme.light, home: const AddEditScreen()));
      await DbHelper.instance.getAll();
      await tester.pump();
    });
    final stockType = find.widgetWithText(
      DropdownButtonFormField<String>,
      kBangleTypes.first,
    );
    expect(find.text('Loose sets'), findsNothing);
    expect(find.text('Add another colour / size'), findsOneWidget);
    await tester.ensureVisible(stockType);
    await tester.tap(stockType);
    await tester.pumpAndSettle();
    expect(find.text(kAllTypes), findsNothing);
    expect(find.text('Churi'), findsWidgets);
  });

  testWidgets('staff box stock card expands all open and sealed contents',
      (tester) async {
    const red = BoxVariant(color: 'Red', size: "2'4", setsPerBox: 2);
    const green = BoxVariant(color: 'Green', size: "2'6", setsPerBox: 1);
    const inventory = BoxInventory(
      id: 'test-box',
      bangleId: 1,
      sealedBoxes: 0,
      configured: true,
      variants: [red, green],
      openBoxes: [
        OpenStockBox(
          id: 'open-box',
          contents: [
            BoxVariant(
                color: 'Red', size: "2'4", setsPerBox: 0, remainingSets: 1),
            BoxVariant(
                color: 'Green', size: "2'6", setsPerBox: 0, remainingSets: 1),
          ],
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      theme: STTheme.light,
      home: Scaffold(
        body: BangleCard(
          bangle: _seedItems().first,
          boxInventory: inventory,
        ),
      ),
    ));
    expect(find.text('Sealed boxes: 0 · Open boxes: 1'), findsNothing);
    await tester.tap(find.byType(BangleCard));
    await tester.pump();
    expect(find.text('Sealed boxes: 0 · Open boxes: 1'), findsOneWidget);
    expect(find.text('Contents of each sealed box'), findsOneWidget);
    expect(find.text('Open box 1'), findsOneWidget);
    expect(find.text("1 × Red 2'4 left"), findsOneWidget);
    expect(find.text("1 × Green 2'6 left"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('custom values are trimmed, de-duplicated and case-insensitive', () {
    expect(normalizeCustomColor('  dusty   rose '), 'Dusty Rose');
    expect(normalizeCustomSize("  2'10  "), "2'10");
    expect(
      buildOptions(
          ['Red'], [' red ', '', 'Teal', 'teal', 'TEAL', 'Dusty Rose']),
      ['Red', 'Teal', 'Dusty Rose'],
    );
    expect(sameOption('Teal', ' teal '), isTrue);
    expect(isCustomOption('Teal', kColors), isTrue);
    expect(isCustomOption('RED', kColors), isFalse);
  });

  testWidgets('sign-in shows progress and restores the button on failure',
      (tester) async {
    final cloudReady = Completer<bool>();
    await tester.pumpWidget(
        MaterialApp(home: LoginScreen(cloudReady: cloudReady.future)));
    final login = find.text('Login as Admin');
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pump();
    expect(find.text('Signing in…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Still connecting…'), findsOneWidget);
    cloudReady.complete(false);
    await tester.pumpAndSettle();
    expect(login, findsOneWidget);
    expect(find.text('Cloud sign-in is unavailable.'), findsOneWidget);
  });

  testWidgets('login labels and inputs stay dark under ThemeMode.dark',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        darkTheme: ThemeData.dark(),
        themeMode: ThemeMode.dark,
        home: const LoginScreen(),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: const [Locale('en', 'US')],
      ),
    );

    // Let the real-async adminExists() DB lookup complete, then rebuild.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    // The "Username" label must not be white (invisible on cream).
    final label = tester.widget<Text>(find.text('Username').first);
    expect(label.style?.color, isNot(Colors.white));
    expect(label.style?.color, AppColors.authLabel);

    // Typed input text must not be white either.
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.style?.color, isNot(Colors.white));
    expect(field.style?.color, AppColors.authInputText);
  });

  test('custom colour and size persist and appear in distinct options',
      () async {
    await DbHelper.instance.insert(
      Bangle(
        imagePath: '',
        description: 'Custom set',
        color: 'Dusty Rose',
        size: "2'10",
        unit: kUnits.first,
        quantity: 4,
        createdAt: DateTime(2026, 2, 1),
      ),
    );

    expect(await DbHelper.instance.getDistinctColors(), contains('Dusty Rose'));
    expect(await DbHelper.instance.getDistinctSizes(), contains("2'10"));
    final rows = await DbHelper.instance.getAll();
    expect(
      rows.firstWhere((b) => b.description == 'Custom set').color,
      'Dusty Rose',
    );
  });

  test('bangle type is saved and restored from the database', () async {
    final id = await DbHelper.instance.insert(
      Bangle(
        imagePath: '',
        type: 'Pola',
        description: 'Pola stock',
        color: 'Red',
        size: kSizes.first,
        unit: kUnits.last,
        quantity: 6,
      ),
    );

    final saved = (await DbHelper.instance.getAll())
        .firstWhere((bangle) => bangle.id == id);
    expect(saved.type, 'Pola');
  });

  test('bangle embeddings round-trip through local storage', () {
    final embedding = List<double>.generate(256, (index) => index / 256);
    final item = Bangle(
      imagePath: 'bangle.jpg',
      description: 'Embedding test',
      color: 'Red',
      size: kSizes.first,
      unit: kUnits.first,
      quantity: 1,
      sets: 3,
      boxes: 2,
      imageEmbedding: embedding,
    );

    final restored = Bangle.fromMap(item.toMap());

    expect(restored.imageEmbedding, embedding);
    expect(restored.sets, 3);
    expect(restored.boxes, 2);
  });

  test('cosine similarity ranks equal and orthogonal embeddings', () {
    final first = List<double>.filled(256, 0)..[0] = 1;
    final same = List<double>.filled(256, 0)..[0] = 2;
    final orthogonal = List<double>.filled(256, 0)..[1] = 1;

    expect(cosineSimilarity(first, same), closeTo(1, 1e-9));
    expect(cosineSimilarity(first, orthogonal), closeTo(0, 1e-9));
  });
}
