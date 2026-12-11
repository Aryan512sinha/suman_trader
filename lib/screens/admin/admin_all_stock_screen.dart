import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../widgets/bangle_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/sync_button.dart';
import 'admin_bill_screen.dart';

class AdminAllStockScreen extends StatefulWidget {
  const AdminAllStockScreen({super.key});

  @override
  State<AdminAllStockScreen> createState() => _AdminAllStockScreenState();
}

class _AdminAllStockScreenState extends State<AdminAllStockScreen>
    with SyncAndReloadMixin<AdminAllStockScreen> {
  List<Bangle> _items = [];
  bool _loading = true;
  Map<String, String> _names = {};

  @override
  void initState() {
    super.initState();
    _load();
    _loadNames();
  }

  Future<void> _loadNames() async {
    final db = await DbHelper.instance.db;
    await db.execute(
        'CREATE TABLE IF NOT EXISTS profiles_cache(id TEXT PRIMARY KEY, username TEXT)');
    final rows = await db.query('profiles_cache');
    if (!mounted) return;
    setState(() {
      _names = {
        for (final r in rows) r['id'] as String: r['username'] as String
      };
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await DbHelper.instance.getAll();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _startBill(Bangle bangle) async {
    await Navigator.of(context).push<int>(
      MaterialPageRoute(
          builder: (_) => AdminBillScreen(
                initialBangle: bangle,
                closeOnSave: true,
              )),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('All Stock'),
        actions: [
          SyncButton(onDone: _load, busy: syncing),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => syncAndReload(_load),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: _items.isEmpty
              ? [const EmptyState(title: 'No stock yet')]
              : _items
                  .map(
                    (b) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: BangleCard(
                        bangle: b,
                        detail: 'Added by ${_names[b.addedBy] ?? 'staff'}',
                        onSell: () => _startBill(b),
                      ),
                    ),
                  )
                  .toList(),
        ),
      ),
    );
  }
}
