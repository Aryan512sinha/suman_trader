import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../sync/sync_service.dart';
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
    _refreshNames();
  }

  Future<void> _refreshNames() async {
    try {
      await _loadNames();
      await SyncService.instance.fetchProfiles();
      if (mounted) await _loadNames();
    } catch (error) {
      debugPrint('[profiles] using cached names: $error');
    }
  }

  Future<void> _loadNames() async {
    final db = await DbHelper.instance.db;
    final rows = await db.query('profiles_cache');
    if (!mounted) return;
    setState(() {
      _names = {
        for (final r in rows) r['id'] as String: r['username'] as String
      };
    });
  }

  Future<void> _load() async {
    final items = await DbHelper.instance.getAll(includeEmbeddings: false);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('All Stock'),
        actions: [
          SyncButton(
              onDone: () async {
                await _load();
                await _refreshNames();
              },
              busy: syncing),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => refreshLocalThenSync(_load),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: _items.isEmpty ? 1 : _items.length,
                itemBuilder: (context, index) {
                  if (_items.isEmpty) {
                    return const EmptyState(title: 'No stock yet');
                  }
                  final b = _items[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: BangleCard(
                        bangle: b,
                        detail: 'Added by ${_names[b.addedBy] ?? 'staff'}',
                        onSell: () => _startBill(b)),
                  );
                },
              ),
      ),
    );
  }
}
