import 'package:flutter/material.dart';

import '../../db/db_helper.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../widgets/sync_button.dart';

class AdminWholesalersScreen extends StatefulWidget {
  const AdminWholesalersScreen({super.key});

  @override
  State<AdminWholesalersScreen> createState() => _AdminWholesalersScreenState();
}

class _AdminWholesalersScreenState extends State<AdminWholesalersScreen>
    with SyncAndReloadMixin<AdminWholesalersScreen> {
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
      final rows = await db.query('bill_customers');
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack('Could not load wholesalers: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wholesalers'),
        actions: [
          SyncButton(onDone: _load, busy: syncing),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => syncAndReload(_load),
        child: _items.isEmpty
            ? const Center(child: Text('No wholesalers yet'))
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: _items.length,
                itemBuilder: (_, i) {
                  final c = _items[i];
                  return ListTile(
                    title: Text(c['name'] ?? ''),
                    subtitle: Text(c['firmName'] ?? ''),
                    trailing: Text(c['phone'] ?? ''),
                  );
                },
              ),
      ),
    );
  }
}
