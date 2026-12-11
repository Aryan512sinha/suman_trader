import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/design/st_tokens.dart';
import 'package:bangle_stock/models/bangle.dart';
import 'package:bangle_stock/screens/admin/admin_bill_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late String path;
  late Database db;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'admin_bill_screen_test.db';
    path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
    db = await DbHelper.instance.db;
  });
  tearDownAll(() async {
    await db.close();
    await databaseFactory.deleteDatabase(path);
  });

  testWidgets('bill keeps its action pinned and shows validation inline',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bangle = Bangle(
      id: 1,
      imagePath: '',
      description: '',
      type: 'Glass',
      color: 'Red',
      size: '2.4',
      sets: 8,
      boxes: 3,
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: STTheme.light,
          home: AdminBillScreen(initialBangle: bangle),
        ),
      );
      await tester.pumpAndSettle();
    });

    expect(find.text('New bill'), findsOneWidget);
    expect(find.text('Glass · Red · 2.4'), findsOneWidget);
    expect(find.text('In stock: 8 sets · 3 boxes'), findsOneWidget);
    final create = find.widgetWithText(FilledButton, 'Create bill');
    final buttonPosition = tester.getCenter(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    final error = tester.widget<Text>(find.text('Select a wholesaler.'));
    expect(error.style?.color, STTokens.danger);

    await tester.ensureVisible(find.byTooltip('Increase Sets'));
    await tester.tap(find.byTooltip('Increase Sets'));
    await tester.ensureVisible(find.widgetWithText(TextField, 'Line price'));
    await tester.enterText(
        find.widgetWithText(TextField, 'Line price'), '123456');
    await tester.pumpAndSettle();
    expect(find.text('Line total ₹1,23,456.00'), findsOneWidget);
    expect(tester.getCenter(create), buttonPosition);

    await tester.ensureVisible(find.text('Retail'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Retail'));
      await tester.pumpAndSettle();
    });
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Due'), findsNothing);
    expect(find.text('₹1,23,456.00'), findsOneWidget);
    await tester.ensureVisible(find.text('Wholesaler'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Wholesaler'));
      await DbHelper.instance.getBillCustomers('wholesaler');
      await tester.pumpAndSettle();
    });
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding(
      bottom: 310 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(find.text('Save').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
