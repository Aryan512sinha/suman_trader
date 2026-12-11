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

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          const AdminInventoryScreen(),
          const AdminAllStockScreen(),
          AdminBillScreen(active: _index == 2),
          AdminWholesalersScreen(active: _index == 3),
          AdminIncomeScreen(active: _index == 4),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Color(0xFFE8DCC8))),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(5, (i) {
              final labels = ['Inventory', 'All Stock', 'Bill', 'Wholesalers', 'Income'];
              final icons = [Icons.inventory_2, Icons.all_inbox, Icons.receipt, Icons.store, Icons.attach_money];
              final active = _index == i;
              return InkWell(
                onTap: () => setState(() => _index = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icons[i], color: active ? const Color(0xFF0F4D3A) : Colors.grey),
                      Text(labels[i],
                          style: TextStyle(
                              color: active ? const Color(0xFF0F4D3A) : Colors.grey,
                              fontWeight: active ? FontWeight.bold : FontWeight.normal,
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
  Widget build(BuildContext context) => Center(child: Text('$title — Coming soon'));
}
