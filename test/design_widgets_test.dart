import 'package:bangle_stock/constants.dart';
import 'package:bangle_stock/design/st_theme.dart';
import 'package:bangle_stock/design/st_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('design widgets render with correct set plurals', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final search = TextEditingController();
    addTearDown(search.dispose);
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
              const STSummaryStrip(items: 3, quantity: 8, low: 1),
              const STSectionLabel('Filters'),
              STSearchField(controller: search, hint: 'Search'),
              const STSelectField<String>(
                value: 'All',
                items: [DropdownMenuItem(value: 'All', child: Text('All'))],
                onChanged: null,
              ),
              const Align(child: STChip(label: 'Red', selected: true)),
              const Align(
                  child:
                      STBadge(label: 'Low stock', tone: STBadgeTone.warning)),
              const STDashedCard(child: Text('Find by photo')),
              const STSegmented(
                  options: ['Day', 'Month'], index: 0, onChanged: _ignoreTap),
              STStepper(label: 'Sets', value: 1, onMinus: () {}, onPlus: () {}),
              const STHeaderAction(
                  icon: Icons.sync, tooltip: 'Sync', onPressed: null),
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
            description:
                'Chemical Apple Trans Red with a longer product description',
            title: 'Very long custom colour name',
            subtitle: 'Ship Chura · 2.12',
            matchLabel: 'Match 0.90',
            sets: 1234,
            boxes: 5678,
          ),
        ),
      ),
    ));
    expect(find.text('In stock'), findsNothing);
    expect(find.text('Match 0.90'), findsOneWidget);
    expect(find.text('Sell'), findsOneWidget);
    final description =
        find.text('Chemical Apple Trans Red with a longer product description');
    expect(tester.widget<Text>(description).maxLines, 2);
    expect(
        tester.getTopLeft(description).dy,
        lessThan(
            tester.getTopLeft(find.text('Very long custom colour name')).dy));
    expect(tester.getSize(find.byType(STStockCard)).height, lessThan(140));
    expect(tester.takeException(), isNull);
  });
}

void _ignoreTap(int index) {}
