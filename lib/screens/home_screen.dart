import 'dart:io';
import 'package:flutter/material.dart';
import '../constants.dart';
import '../db/db_helper.dart';
import '../models/bangle.dart';
import 'add_edit_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Bangle> _all = [];
  String _search = '';
  String _colorFilter = 'All';
  String _sizeFilter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await DbHelper.instance.getAll();
    if (mounted) setState(() => _all = data);
  }

  List<Bangle> get _filtered => _all.where((b) {
        final okColor = _colorFilter == 'All' || b.color == _colorFilter;
        final okSize = _sizeFilter == 'All' || b.size == _sizeFilter;
        final okSearch = _search.isEmpty ||
            b.description.toLowerCase().contains(_search.toLowerCase());
        return okColor && okSize && okSearch;
      }).toList();

  Future<void> _openForm([Bangle? b]) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AddEditScreen(bangle: b)),
    );
    if (changed == true) _load();
  }

  // Reduce stock when sold
  Future<void> _sellDialog(Bangle b) async {
    int sell = 1;
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Sell ${b.unit}s'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('In stock: ${b.quantity} ${b.unit}'),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton.filledTonal(
                onPressed: sell > 1 ? () => setD(() => sell--) : null,
                icon: const Icon(Icons.remove),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text('$sell', style: const TextStyle(fontSize: 28)),
              ),
              IconButton.filledTonal(
                onPressed: sell < b.quantity ? () => setD(() => sell++) : null,
                icon: const Icon(Icons.add),
              ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, sell),
              child: Text('Sold $sell ${b.unit}'),
            ),
          ],
        ),
      ),
    );
    if (result != null) {
      await DbHelper.instance.setQuantity(b.id!, b.quantity - result);
      _load();
    }
  }

  Future<void> _confirmDelete(Bangle b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this item?'),
        content: const Text('This removes it from stock completely.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await DbHelper.instance.delete(b.id!);
      _load();
    }
  }

  Widget _filterDropdown(String label, String value, List<String> items, ValueChanged<String> onChanged) {
    return Expanded(
      child: DropdownButtonFormField<String>(
        value: value,
        isDense: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: ['All', ...items].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
        onChanged: (v) => onChanged(v!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('Bangle Stock')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add Stock'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search description',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(children: [
            _filterDropdown('Colour', _colorFilter, kColors, (v) => setState(() => _colorFilter = v)),
            const SizedBox(width: 10),
            _filterDropdown('Size', _sizeFilter, kSizes, (v) => setState(() => _sizeFilter = v)),
          ]),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('No stock yet. Tap "Add Stock".'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 90),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _card(items[i]),
                ),
        ),
      ]),
    );
  }

  Widget _card(Bangle b) {
    final out = b.quantity == 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _openForm(b),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: File(b.imagePath).existsSync()
                  ? Image.file(File(b.imagePath), width: 90, height: 90, fit: BoxFit.cover)
                  : const SizedBox(width: 90, height: 90, child: Icon(Icons.broken_image)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${b.color}  •  ${b.size}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                if (b.description.isNotEmpty)
                  Text(b.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Text(
                  out ? 'Out of stock' : '${b.quantity} ${b.unit}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: out ? Colors.red : Colors.green.shade700,
                  ),
                ),
              ]),
            ),
            Column(children: [
              FilledButton(
                onPressed: out ? null : () => _sellDialog(b),
                child: const Text('Sell'),
              ),
              IconButton(
                onPressed: () => _confirmDelete(b),
                icon: const Icon(Icons.delete_outline),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
