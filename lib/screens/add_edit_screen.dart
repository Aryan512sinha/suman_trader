import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../constants.dart';
import '../db/db_helper.dart';
import '../models/bangle.dart';

class AddEditScreen extends StatefulWidget {
  final Bangle? bangle; // null = add new
  const AddEditScreen({super.key, this.bangle});

  @override
  State<AddEditScreen> createState() => _AddEditScreenState();
}

class _AddEditScreenState extends State<AddEditScreen> {
  final _desc = TextEditingController();
  final _qty = TextEditingController(text: '1');
  String? _imagePath;
  String _color = kColors.first;
  String _size = kSizes.first;
  String _unit = kUnits.first;

  @override
  void initState() {
    super.initState();
    final b = widget.bangle;
    if (b != null) {
      _imagePath = b.imagePath;
      _desc.text = b.description;
      _qty.text = b.quantity.toString();
      _color = b.color;
      _size = b.size;
      _unit = b.unit;
    }
  }

  int get _qtyValue => int.tryParse(_qty.text) ?? 0;

  void _changeQty(int delta) {
    final v = (_qtyValue + delta).clamp(0, 99999);
    setState(() => _qty.text = v.toString());
  }

  Future<void> _pickImage(ImageSource source) async {
    final x = await ImagePicker().pickImage(source: source, imageQuality: 70, maxWidth: 1200);
    if (x == null) return;
    // copy into app storage so the photo is never lost
    final dir = await getApplicationDocumentsDirectory();
    final saved = await File(x.path)
        .copy(p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}.jpg'));
    setState(() => _imagePath = saved.path);
  }

  void _showPickerSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.camera_alt),
            title: const Text('Take photo'),
            onTap: () { Navigator.pop(context); _pickImage(ImageSource.camera); },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () { Navigator.pop(context); _pickImage(ImageSource.gallery); },
          ),
        ]),
      ),
    );
  }

  Future<void> _save() async {
    if (_imagePath == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please add a photo')));
      return;
    }
    if (_qtyValue <= 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Quantity must be at least 1')));
      return;
    }
    final b = Bangle(
      id: widget.bangle?.id,
      imagePath: _imagePath!,
      description: _desc.text.trim(),
      color: _color,
      size: _size,
      unit: _unit,
      quantity: _qtyValue,
      createdAt: widget.bangle?.createdAt,
    );
    if (widget.bangle == null) {
      await DbHelper.instance.insert(b);
    } else {
      await DbHelper.instance.update(b);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Widget _dropdown(String label, String value, List<String> items, ValueChanged<String> onChanged) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: items.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
      onChanged: (v) => onChanged(v!),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.bangle == null ? 'Add Bangles' : 'Edit Bangles')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GestureDetector(
            onTap: _showPickerSheet,
            child: Container(
              height: 220,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: _imagePath == null
                  ? const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo, size: 48),
                        SizedBox(height: 8),
                        Text('Tap to add photo'),
                      ],
                    )
                  : Image.file(File(_imagePath!), fit: BoxFit.cover, width: double.infinity),
            ),
          ),
          const SizedBox(height: 16),
          _dropdown('Colour', _color, kColors, (v) => setState(() => _color = v)),
          const SizedBox(height: 12),
          _dropdown('Size', _size, kSizes, (v) => setState(() => _size = v)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              flex: 2,
              child: _dropdown('Unit', _unit, kUnits, (v) => setState(() => _unit = v)),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(onPressed: () => _changeQty(-1), icon: const Icon(Icons.remove)),
            SizedBox(
              width: 70,
              child: TextField(
                controller: _qty,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(labelText: 'Qty', border: OutlineInputBorder()),
                onChanged: (_) => setState(() {}),
              ),
            ),
            IconButton.filledTonal(onPressed: () => _changeQty(1), icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _desc,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Description (design, price, notes...)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Save'),
            ),
          ),
        ],
      ),
    );
  }
}
