import 'package:flutter/material.dart';

import '../../db/db_helper.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../widgets/sync_button.dart';

class AdminIncomeScreen extends StatefulWidget {
  const AdminIncomeScreen({super.key});

  @override
  State<AdminIncomeScreen> createState() => _AdminIncomeScreenState();
}

class _AdminIncomeScreenState extends State<AdminIncomeScreen>
    with SyncAndReloadMixin<AdminIncomeScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final db = await DbHelper.instance.db;
      final rows = await db.query(
        'local_bills',
        orderBy: 'created_at DESC, id DESC',
      );
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack('Could not load income: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Income'),
        actions: [
          SyncButton(onDone: _load, busy: syncing),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => syncAndReload(_load),
        child: _items.isEmpty
            ? const Center(child: Text('No income records yet'))
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: _items.length,
                itemBuilder: (_, i) {
                  final b = _items[i];
                  return ListTile(
                    title: Text('Bill #${b['id']}'),
                    subtitle: Text('${b['customerType'] ?? ''} · ${b['createdAt'] ?? ''}'),
                    trailing: Text('₹ ${b['total'] ?? '0'}'),
                  );
                },
              ),
      ),
    );
  }
}
