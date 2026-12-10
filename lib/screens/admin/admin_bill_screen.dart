import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../models/box_inventory.dart';
<<<<<<< HEAD
import 'bill_history_screen.dart';
import 'bill_preview_screen.dart';
=======
import '../../sync/sync_reload_mixin.dart';
>>>>>>> 4be4c0f (Pull-to-refresh sync for admin screens)
import '../../theme/app_colors.dart';
import '../../widgets/bangle_image.dart';
import '../../widgets/sync_button.dart';

class AdminBillScreen extends StatefulWidget {
  const AdminBillScreen({
    super.key,
    this.initialBangle,
    this.closeOnSave = false,
  });

  final Bangle? initialBangle;
  final bool closeOnSave;

  @override
  State<AdminBillScreen> createState() => _AdminBillScreenState();
}

class _AdminBillScreenState extends State<AdminBillScreen>
    with SyncAndReloadMixin<AdminBillScreen> {
  static const _customerTypes = {
    'Wholesaler': 'wholesaler',
    'Retailer': 'retail',
  };

  final List<_BillLine> _lines = [];
  final TextEditingController _discountPercent =
      TextEditingController(text: '0');
  final TextEditingController _paidAmount = TextEditingController(text: '0');
  List<Map<String, Object?>> _customers = [];
  List<Bangle> _stock = [];
  final Map<int, BoxInventory> _boxInventories = {};
  String _customerType = 'wholesaler';
  int? _selectedCustomerId;
  bool _loadingCustomers = true;
  bool _saving = false;

  double get _subtotal => _lines.fold(0, (sum, line) => sum + line.total);
  double get _discountRate {
    if (_customerType != 'wholesaler') return 0;
    return (double.tryParse(_discountPercent.text.trim()) ?? 0)
        .clamp(0, 100)
        .toDouble();
  }

  double get _discountAmount => _roundCurrency(_subtotal * _discountRate / 100);
  double get _total => _roundCurrency(_subtotal - _discountAmount);
  double get _paid => _customerType == 'wholesaler'
      ? (double.tryParse(_paidAmount.text.trim()) ?? 0)
      : 0;
  double get _due => _roundCurrency(_total - _paid);

  @override
  void initState() {
    super.initState();
    final initialBangle = widget.initialBangle;
    if (initialBangle != null) {
      final line = _newLine(initialBangle);
      _lines.add(line);
    }
    _discountPercent.addListener(_refreshTotal);
    _paidAmount.addListener(_refreshTotal);
    _loadStock();
    _loadCustomers();
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _discountPercent.dispose();
    _paidAmount.dispose();
    super.dispose();
  }

  Future<void> _loadStock() async {
    try {
      final stock = await DbHelper.instance.getAll();
      final inventories = <int, BoxInventory>{};
      for (final item in stock) {
        final inventory = await DbHelper.instance.getBoxInventory(item.id!);
        if (inventory != null) inventories[item.id!] = inventory;
      }
      if (mounted) {
        setState(() {
          _stock = stock;
          _boxInventories
            ..clear()
            ..addAll(inventories);
          for (final line in _lines) {
            line.boxInventory = _boxInventories[line.bangle.id];
          }
        });
      }
    } catch (error) {
      if (mounted) _showMessage('Could not load stock: $error', isError: true);
    }
  }

  Future<void> _loadCustomers() async {
    setState(() => _loadingCustomers = true);
    try {
      final customers = await DbHelper.instance.getBillCustomers(_customerType);
      if (!mounted) return;
      setState(() {
        _customers = customers;
        if (!_customers
            .any((customer) => customer['id'] == _selectedCustomerId)) {
          _selectedCustomerId = null;
        }
        _loadingCustomers = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingCustomers = false);
      _showMessage('Could not load customers: $error', isError: true);
    }
  }

  void _addLine(Bangle bangle) {
    final existing = _lines.where((line) => line.bangle.id == bangle.id);
    if (existing.isNotEmpty) {
      _showMessage('${bangle.color} is already on this bill.');
      return;
    }
    final line = _newLine(bangle);
    setState(() => _lines.add(line));
  }

  _BillLine _newLine(Bangle bangle) {
    final line = _BillLine(bangle);
    line.boxInventory = _boxInventories[bangle.id];
    line.sets.addListener(_refreshTotal);
    line.boxes.addListener(_refreshTotal);
    line.unitPrice.addListener(_refreshTotal);
    return line;
  }

  void _removeLine(_BillLine line) {
    setState(() => _lines.remove(line));
    line.dispose();
  }

  void _refreshTotal() {
    if (mounted) setState(() {});
  }

  List<Bangle> _colorVariants(_BillLine line) {
    final variants = <String, Bangle>{};
    for (final bangle in _stock) {
      if (bangle.type == line.bangle.type && bangle.size == line.bangle.size) {
        variants.putIfAbsent(bangle.color.toLowerCase(), () => bangle);
      }
    }
    variants[line.bangle.color.toLowerCase()] = line.bangle;
    return variants.values.toList();
  }

  void _selectColor(_BillLine line, int? bangleId) {
    if (bangleId == null) return;
    final variants = _colorVariants(line);
    final selected = variants.firstWhere((bangle) => bangle.id == bangleId);
    if (selected.id == line.bangle.id) return;
    setState(() => line.bangle = selected);
    line.sets.text = '0';
    line.boxes.text = '0';
  }

  Future<void> _changeCustomerType(String? type) async {
    if (type == null || type == _customerType) return;
    setState(() {
      _customerType = type;
      _selectedCustomerId = null;
      _customers = [];
    });
    await _loadCustomers();
  }

  Future<void> _addCustomer() async {
    final details = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _NewCustomerDialog(
        customerType: _customerType,
        customerLabel: _customerTypes.entries
            .firstWhere((entry) => entry.value == _customerType)
            .key,
      ),
    );
    if (details == null || !mounted) return;
    try {
      final id = await DbHelper.instance.saveBillCustomer(
        customerType: _customerType,
        name: details['name']!,
        firmName: details['firmName'],
        gstNo: details['gstNo'],
        phone: details['phone'],
        address: details['address'],
      );
      await _loadCustomers();
      if (mounted) setState(() => _selectedCustomerId = id);
    } catch (error) {
      if (mounted) {
        _showMessage('Could not save customer: $error', isError: true);
      }
    }
  }

  Future<void> _chooseBangle() async {
    final stock = await DbHelper.instance.getAll();
    if (!mounted) return;
    setState(() => _stock = stock);
    final candidates = stock.where((bangle) {
      final inventory = _boxInventories[bangle.id];
      return inventory == null
          ? bangle.sets > 0 || bangle.boxes > 0
          : inventory.sealedBoxes > 0 || inventory.openBoxes.isNotEmpty;
    }).toList();
    final selected = await showModalBottomSheet<Bangle>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: candidates.isEmpty
              ? const Center(child: Text('No stock available to add.'))
              : ListView(
                  children: [
                    for (final bangle in candidates)
                      ListTile(
                        leading: BangleImage(
                          path: bangle.imagePath,
                          remotePath: bangle.imageRemotePath,
                          bangleId: bangle.id,
                          width: 48,
                          height: 48,
                          thumbnail: true,
                        ),
                        title: Text('${bangle.type} · ${bangle.color}'),
                        subtitle: Text(
                          '${bangle.size} · ${bangle.sets} sets · ${bangle.boxes} boxes',
                        ),
                        onTap: () => Navigator.pop(context, bangle),
                      ),
                  ],
                ),
        ),
      ),
    );
    if (selected != null && mounted) _addLine(selected);
  }

  Future<void> _createBill() async {
    if (_saving) return;
    if (_selectedCustomerId == null) {
      _showMessage(
          'Select a ${_customerType == 'retail' ? 'retailer' : 'wholesaler'}.',
          isError: true);
      return;
    }
    if (_lines.isEmpty) {
      _showMessage('Add at least one bangle to the bill.', isError: true);
      return;
    }
    for (final line in _lines) {
      final sets = int.tryParse(line.sets.text.trim());
      final boxes = int.tryParse(line.boxes.text.trim());
      final unitPrice = double.tryParse(line.unitPrice.text.trim());
      if (line.boxInventory case final inventory?) {
        final quantity = int.tryParse(line.sets.text.trim());
        if (!inventory.configured) {
          _showMessage('Staff must enter this box’s contents first.',
              isError: true);
          return;
        }
        if (quantity == null ||
            quantity < 1 ||
            unitPrice == null ||
            !unitPrice.isFinite ||
            unitPrice < 0) {
          _showMessage('Enter a valid quantity and price.', isError: true);
          return;
        }
        if (line.saleMode == 'box' && quantity > inventory.sealedBoxes) {
          _showMessage(
              'Only ${inventory.sealedBoxes} sealed boxes are available.',
              isError: true);
          return;
        }
        if (line.saleMode == 'loose' &&
            (line.variantColor == null || line.variantSize == null)) {
          _showMessage('Choose the loose-set colour and size.', isError: true);
          return;
        }
        continue;
      }
      if (sets == null ||
          sets < 0 ||
          boxes == null ||
          boxes < 0 ||
          sets + boxes < 1) {
        _showMessage('Enter at least one set or box for ${line.bangle.color}.',
            isError: true);
        return;
      }
      if (sets > line.bangle.sets || boxes > line.bangle.boxes) {
        _showMessage(
          'Available for ${line.bangle.color}: ${line.bangle.sets} sets and ${line.bangle.boxes} boxes.',
          isError: true,
        );
        return;
      }
      if (unitPrice == null || !unitPrice.isFinite || unitPrice < 0) {
        _showMessage('Enter a valid selling price for ${line.bangle.color}.',
            isError: true);
        return;
      }
    }
    final discountPercent = _customerType == 'wholesaler'
        ? double.tryParse(_discountPercent.text.trim())
        : 0.0;
    final paidAmount = _customerType == 'wholesaler'
        ? double.tryParse(_paidAmount.text.trim())
        : 0.0;
    if (discountPercent == null ||
        !discountPercent.isFinite ||
        discountPercent < 0 ||
        discountPercent > 100) {
      _showMessage('Enter a discount between 0 and 100%.', isError: true);
      return;
    }
    if (paidAmount == null ||
        !paidAmount.isFinite ||
        paidAmount < 0 ||
        paidAmount > _total) {
      _showMessage(
        'Enter a paid amount between ₹0 and ${_formatAmount(_total)}.',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final billId = await DbHelper.instance.saveBill(
        customerId: _selectedCustomerId!,
        customerType: _customerType,
        discountPercent: discountPercent,
        paidAmount: paidAmount,
        items: [
          for (final line in _lines)
            if (line.boxInventory case final inventory?)
              {
                'bangle_id': line.bangle.id!,
                'box_inventory_id': inventory.id,
                'sale_mode': line.saleMode,
                'quantity': int.parse(line.sets.text.trim()),
                'color': line.variantColor,
                'size': line.variantSize,
                'sets': line.saleMode == 'loose'
                    ? int.parse(line.sets.text.trim())
                    : 0,
                'boxes': line.saleMode == 'box'
                    ? int.parse(line.sets.text.trim())
                    : 0,
                'unit_price': double.parse(line.unitPrice.text.trim()),
              }
            else
              {
                'bangle_id': line.bangle.id!,
                'sets': int.parse(line.sets.text.trim()),
                'boxes': int.parse(line.boxes.text.trim()),
                'unit_price': double.parse(line.unitPrice.text.trim()),
              },
        ],
      );
      if (!mounted) return;
      _showMessage('Bill #$billId created · Total ${_formatAmount(_total)}');
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BillPreviewScreen(billId: billId)),
      );
      if (!mounted) return;
      if (widget.closeOnSave) {
        Navigator.of(context).pop(billId);
      } else {
        setState(() {
          for (final line in _lines) {
            line.dispose();
          }
          _lines.clear();
          _selectedCustomerId = null;
        });
        _discountPercent.text = '0';
        _paidAmount.text = '0';
        await _loadStock();
      }
    } catch (error) {
      if (mounted) _showMessage('Could not create bill: $error', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.outOfStock : AppColors.darkGreen,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        toolbarHeight: 72,
        backgroundColor: AppColors.darkGreen,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Admin',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.gold,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'New Bill',
              style: textTheme.titleLarge?.copyWith(color: Colors.white),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Bill history',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BillHistoryScreen()),
              );
            },
          ),
          SyncButton(onDone: _loadStock, busy: syncing),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => syncAndReload(_loadStock),
              child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              children: [
                _fieldLabel('Customer type', textTheme),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _customerType,
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: AppColors.surfaceWhite,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'wholesaler',
                      child: Text('Wholesaler'),
                    ),
                    DropdownMenuItem(value: 'retail', child: Text('Retailer')),
                  ],
                  onChanged: _changeCustomerType,
                ),
                const SizedBox(height: 12),
                _fieldLabel(
                  _customerType == 'retail'
                      ? 'Select retailer'
                      : 'Select wholesaler',
                  textTheme,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _selectedCustomerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: AppColors.surfaceWhite,
                        ),
                        hint: Text(
                            _loadingCustomers ? 'Loading...' : 'Choose name'),
                        items: [
                          for (final customer in _customers)
                            DropdownMenuItem(
                              value: customer['id'] as int,
                              child: Text(
                                customer['name'] as String,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _loadingCustomers
                            ? null
                            : (id) => setState(() => _selectedCustomerId = id),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _addCustomer,
                      child: const Text('Add'),
                    ),
                  ],
                ),
                if (_customerType == 'wholesaler') ...[
                  const SizedBox(height: 5),
                  Text(
                    'New wholesaler? Add name, firm, GST no, phone and address.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.darkGreen,
                      fontSize: 11,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                for (final line in _lines) ...[
                  _billLineCard(line, textTheme),
                  const SizedBox(height: 10),
                ],
                OutlinedButton.icon(
                  onPressed: _chooseBangle,
                  icon: const Icon(Icons.add),
                  label: const Text('Add more bangles'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: AppColors.darkGreen,
                    side: const BorderSide(color: AppColors.darkGreen),
                  ),
                ),
                const SizedBox(height: 12),
                _totalCard(textTheme),
              ],
            ),
          ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton(
                onPressed: _saving ? null : _createBill,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: AppColors.darkGreen,
                  foregroundColor: Colors.white,
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Create bill'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _billLineCard(_BillLine line, TextTheme textTheme) {
    final bangle = line.bangle;
    final inventory = line.boxInventory;
    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.beigeBorder, width: 0.6),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: BangleImage(
                    path: bangle.imagePath,
                    remotePath: bangle.imageRemotePath,
                    bangleId: bangle.id,
                    width: 60,
                    height: 64,
                    thumbnail: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bangle.type,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium,
                      ),
                      Text(
                        bangle.size,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove bangle',
                  onPressed: () => _removeLine(line),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (inventory != null) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: line.saleMode,
                decoration: const InputDecoration(labelText: 'Sell as'),
                items: const [
                  DropdownMenuItem(value: 'loose', child: Text('Loose set')),
                  DropdownMenuItem(value: 'box', child: Text('Whole box')),
                ],
                onChanged: (value) => setState(() {
                  line.saleMode = value ?? 'loose';
                  line.sets.text = '0';
                }),
              ),
              if (line.saleMode == 'loose') ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: line.selectedVariantKey(inventory),
                  decoration:
                      const InputDecoration(labelText: 'Set colour and size'),
                  items: [
                    for (final variant in inventory.variants)
                      DropdownMenuItem(
                        value: '${variant.color}|${variant.size}',
                        child: Text('${variant.color} · ${variant.size}'),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    final parts = value?.split('|');
                    line.variantColor = parts?.first;
                    line.variantSize =
                        parts != null && parts.length > 1 ? parts[1] : null;
                  }),
                ),
                Text(
                  'Open boxes: ${inventory.totalOpenBoxes}. '
                  'Sealed boxes: ${inventory.sealedBoxes}',
                  style: textTheme.bodySmall,
                ),
                for (final open in inventory.openBoxes)
                  Text(
                    'Open ${open.id.substring(0, 6)}: ${open.contents.where((c) => (c.remainingSets ?? 0) > 0).map((c) => '${c.color} ${c.size} × ${c.remainingSets}').join(', ')}',
                    style: textTheme.bodySmall,
                  ),
              ],
              _numberField(
                label: line.saleMode == 'loose'
                    ? 'Number of sets'
                    : 'Number of boxes',
                controller: line.sets,
                integerOnly: true,
              ),
            ] else ...[
              DropdownButtonFormField<int>(
                key: ValueKey('bill-color-${line.hashCode}'),
                initialValue: bangle.id,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Colour',
                  filled: true,
                  fillColor: AppColors.surfaceWhite,
                ),
                items: [
                  for (final variant in _colorVariants(line))
                    DropdownMenuItem(
                      value: variant.id!,
                      child: Text(variant.color),
                    ),
                ],
                onChanged: (id) => _selectColor(line, id),
              ),
              const SizedBox(height: 10),
              Text(
                'Available: ${bangle.sets} sets · ${bangle.boxes} boxes',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      label: 'No. of sets',
                      controller: line.sets,
                      integerOnly: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _numberField(
                      label: 'No. of boxes',
                      controller: line.boxes,
                      integerOnly: true,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            _numberField(
              label: 'Selling price',
              controller: line.unitPrice,
            ),
            const SizedBox(height: 8),
            Text(
              'Line total ${_formatAmount(line.total)}',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.darkGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberField({
    required String label,
    required TextEditingController controller,
    bool integerOnly = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: integerOnly
          ? TextInputType.number
          : const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: integerOnly
          ? [FilteringTextInputFormatter.digitsOnly]
          : [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppColors.surfaceWhite,
      ),
    );
  }

  Widget _totalCard(TextTheme textTheme) {
    return Card(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.beigeBorder, width: 0.6),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: _customerType == 'wholesaler'
            ? Column(
                children: [
                  _summaryRow(
                    'Subtotal',
                    Text(
                      _formatAmount(_subtotal),
                      style: textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _summaryRow(
                    'Discount %',
                    _summaryInput(_discountPercent),
                  ),
                  const SizedBox(height: 8),
                  _summaryRow(
                    'Paid',
                    _summaryInput(_paidAmount),
                  ),
                  const Divider(height: 18),
                  _summaryRow(
                    'Due',
                    Text(
                      _formatAmount(_due),
                      style: textTheme.titleMedium?.copyWith(
                        color: AppColors.outOfStock,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Text(
                    'Total amount',
                    style: textTheme.titleMedium?.copyWith(fontSize: 14),
                  ),
                  const Spacer(),
                  Text(
                    _formatAmount(_subtotal),
                    style: textTheme.titleMedium?.copyWith(
                      color: AppColors.darkGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _summaryRow(String label, Widget value) => Row(
        children: [
          Expanded(child: Text(label)),
          SizedBox(width: 128, child: value),
        ],
      );

  Widget _summaryInput(TextEditingController controller) => TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
        ],
        decoration: const InputDecoration(
          hintText: '0',
          filled: true,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      );

  Widget _fieldLabel(String text, TextTheme textTheme) => Text(
        text,
        style: textTheme.bodySmall?.copyWith(color: AppColors.darkGreen),
      );

  double _roundCurrency(double value) => (value * 100).round() / 100;

  String _formatAmount(double value) => '₹ ${value.toStringAsFixed(2)}';
}

class _BillLine {
  _BillLine(this.bangle)
      : sets = TextEditingController(text: '0'),
        boxes = TextEditingController(text: '0'),
        unitPrice = TextEditingController(text: '0');

  Bangle bangle;
  final TextEditingController sets;
  final TextEditingController boxes;
  final TextEditingController unitPrice;
  BoxInventory? boxInventory;
  String saleMode = 'loose';
  String? variantColor;
  String? variantSize;

  String? selectedVariantKey(BoxInventory inventory) {
    if (variantColor != null && variantSize != null) {
      return '$variantColor|$variantSize';
    }
    if (inventory.variants.isEmpty) return null;
    variantColor = inventory.variants.first.color;
    variantSize = inventory.variants.first.size;
    return '$variantColor|$variantSize';
  }

  double get total {
    final setCount = int.tryParse(sets.text.trim()) ?? 0;
    final boxCount = int.tryParse(boxes.text.trim()) ?? 0;
    final price = double.tryParse(unitPrice.text.trim()) ?? 0;
    return (setCount + boxCount) * price;
  }

  void dispose() {
    sets.dispose();
    boxes.dispose();
    unitPrice.dispose();
  }
}

class _NewCustomerDialog extends StatefulWidget {
  const _NewCustomerDialog({
    required this.customerType,
    required this.customerLabel,
  });

  final String customerType;
  final String customerLabel;

  @override
  State<_NewCustomerDialog> createState() => _NewCustomerDialogState();
}

class _NewCustomerDialogState extends State<_NewCustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _firmName = TextEditingController();
  final _gstNo = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _firmName.dispose();
    _gstNo.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWholesaler = widget.customerType == 'wholesaler';
    return AlertDialog(
      title: Text('Add ${widget.customerLabel.toLowerCase()}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _textField(_name, 'Name', required: true),
              if (isWholesaler) ...[
                _textField(_firmName, 'Firm name'),
                _textField(_gstNo, 'GST number'),
                _textField(_phone, 'Phone'),
                _textField(_address, 'Address'),
              ] else
                _textField(_phone, 'Phone'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, {
              'name': _name.text.trim(),
              'firmName': _firmName.text.trim(),
              'gstNo': _gstNo.text.trim(),
              'phone': _phone.text.trim(),
              'address': _address.text.trim(),
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    bool required = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(labelText: label),
          validator: required
              ? (value) =>
                  value == null || value.trim().isEmpty ? 'Enter $label' : null
              : null,
        ),
      );
}
