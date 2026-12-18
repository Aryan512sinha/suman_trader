import 'package:material_ui/material_ui.dart';

import '../../design/st_widgets.dart';
import '../../services/wholesaler_reminders.dart';
import 'package:flutter/services.dart';
import 'admin_bill_screen.dart';
import 'admin_income_screen.dart';
import 'admin_inventory_screen.dart';
import 'admin_supplier_purchases_screen.dart';
import 'admin_wholesalers_screen.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  final _pager = PageController();
  final _reminderTarget = ValueNotifier<int?>(null);
  int _index = 0;

  @override
  void initState() {
    super.initState();
    reminderChannel.setMethodCallHandler((call) async {
      if (call.method == 'targetAvailable') await _takeReminder();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeReminder());
  }

  Future<void> _takeReminder() async {
    try {
      final id = await reminderChannel.invokeMethod<int>('takeTarget');
      if (mounted && id != null && _pager.hasClients) {
        _reminderTarget.value = id;
        _pager.jumpToPage(2);
      }
    } on MissingPluginException {
      // Wholesaler notification navigation is Android-only.
    }
  }

  @override
  void dispose() {
    reminderChannel.setMethodCallHandler(null);
    _reminderTarget.dispose();
    _pager.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (!_pager.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pager.jumpToPage(index);
    } else {
      _pager.animateToPage(index,
          duration: const Duration(milliseconds: 275), curve: Curves.easeInOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageView.builder(
        controller: _pager,
        itemCount: 5,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) => _KeepAdminPage(
            child: switch (index) {
          0 => const AdminInventoryScreen(),
          1 => AdminBillScreen(active: _index == index),
          2 => AdminWholesalersScreen(
              active: _index == index, reminderTarget: _reminderTarget),
          3 => AdminSupplierPurchasesScreen(active: _index == index),
          _ => AdminIncomeScreen(active: _index == index),
        }),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: STBottomNav(
          pager: _pager,
          index: _index,
          onTap: _select,
          items: const [
            STNavItem(icon: Icons.inventory_2, label: 'Inventory'),
            STNavItem(icon: Icons.receipt, label: 'Bill'),
            STNavItem(icon: Icons.store, label: 'Wholesalers'),
            STNavItem(icon: Icons.shopping_bag, label: 'Purchases'),
            STNavItem(icon: Icons.attach_money, label: 'Income'),
          ],
        ),
      ),
    );
  }
}

class _KeepAdminPage extends StatefulWidget {
  const _KeepAdminPage({required this.child});
  final Widget child;

  @override
  State<_KeepAdminPage> createState() => _KeepAdminPageState();
}

class _KeepAdminPageState extends State<_KeepAdminPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
