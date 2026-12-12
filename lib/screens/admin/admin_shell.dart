import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:material_ui/material_ui.dart';

import 'admin_all_stock_screen.dart';
import 'admin_bill_screen.dart';
import 'admin_income_screen.dart';
import 'admin_inventory_screen.dart';
import 'admin_wholesalers_screen.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    value: 1,
  );

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (_index == index) return;
    if (kProfileMode) {
      final tap = Stopwatch()..start();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        debugPrint(
            '[perf] tab $index tap to first frame: ${tap.elapsedMilliseconds} ms');
      });
    }
    setState(() {
      _index = index;
      _visited.add(index);
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _fade.value = 1;
    } else {
      _fade.forward(from: 0);
    }
  }

  int _index = 0;
  final _visited = {0};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FadeTransition(
          opacity: MediaQuery.disableAnimationsOf(context)
              ? kAlwaysCompleteAnimation
              : _fade,
          child: IndexedStack(
            index: _index,
            children: [
              const AdminInventoryScreen(),
              if (_visited.contains(1))
                const AdminAllStockScreen()
              else
                const SizedBox.shrink(),
              if (_visited.contains(2))
                AdminBillScreen(active: _index == 2)
              else
                const SizedBox.shrink(),
              if (_visited.contains(3))
                AdminWholesalersScreen(active: _index == 3)
              else
                const SizedBox.shrink(),
              if (_visited.contains(4))
                AdminIncomeScreen(active: _index == 4)
              else
                const SizedBox.shrink(),
            ],
          )),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE8DCC8))),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(5, (i) {
              final labels = [
                'Inventory',
                'All Stock',
                'Bill',
                'Wholesalers',
                'Income'
              ];
              final icons = [
                Icons.inventory_2,
                Icons.all_inbox,
                Icons.receipt,
                Icons.store,
                Icons.attach_money
              ];
              final active = _index == i;
              return InkWell(
                onTap: () => _select(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icons[i],
                          color:
                              active ? const Color(0xFF0F4D3A) : Colors.grey),
                      Text(labels[i],
                          style: TextStyle(
                              color: active
                                  ? const Color(0xFF0F4D3A)
                                  : Colors.grey,
                              fontWeight:
                                  active ? FontWeight.bold : FontWeight.normal,
                              fontSize: 11)),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) =>
      Center(child: Text('$title — Coming soon'));
}
