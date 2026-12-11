import 'package:bangle_stock/constants.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/design/st_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('design widgets render with correct set plurals', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: STTheme.light,
        home: Scaffold(
          body: ListView(
            children: [
              const STHeader(eyebrow: 'Inventory', title: 'Stock'),
              const STStat(
                icon: Icons.inventory_2,
                value: '3',
                label: 'Items',
              ),
              STStockCard(
                photo: const SizedBox.expand(),
                title: 'Bangles',
                subtitle: 'Red · size 2’4',
                sets: 1,
                boxes: 2,
                dotColor: swatchFor('Red'),
                onSell: () {},
              ),
              STStockCard(
                photo: const SizedBox.expand(),
                title: 'Blue bangles',
                subtitle: 'Blue · size 2’6',
                sets: 2,
                boxes: 0,
                dotColor: swatchFor('Blue'),
                onSell: () {},
              ),
            ],
          ),
          bottomNavigationBar: const STBottomNav(
            items: [
              STNavItem(icon: Icons.inventory_2, label: 'Stock'),
              STNavItem(icon: Icons.receipt, label: 'Bills'),
            ],
            index: 0,
            onTap: _ignoreTap,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 set', findRichText: true), findsOneWidget);
    expect(find.text('2 sets', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact stock card fits at 360 dp with 1.3x text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(MaterialApp(
      theme: STTheme.light,
      home: const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(16),
          child: STStockCard(
            photo: SizedBox.expand(),
            title: 'Very long custom colour name',
            subtitle: 'Ship Chura · 2.12',
            matchLabel: 'Match 0.90',
            sets: 1234,
            boxes: 5678,
          ),
        ),
      ),
    ));
    expect(find.text('In stock'), findsOneWidget);
    expect(find.text('Match 0.90'), findsOneWidget);
    expect(find.text('Sell'), findsOneWidget);
    expect(tester.getSize(find.byType(STStockCard)).height, lessThan(105));
    expect(tester.takeException(), isNull);
  });
}

void _ignoreTap(int index) {}
