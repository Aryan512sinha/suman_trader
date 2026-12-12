import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../models/bangle.dart';
import '../../models/box_inventory.dart';
import '../../services/bill_pdf_service.dart';
import '../../services/billing_calculations.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../widgets/bangle_image.dart';
import '../../widgets/sync_button.dart';
import 'bill_history_screen.dart';
import 'bill_preview_screen.dart';

class AdminBillScreen extends StatefulWidget {
  const AdminBillScreen({
    super.key,
    this.initialBangle,
    this.closeOnSave = false,
    this.active = true,
  });

  final Bangle? initialBangle;
  final bool closeOnSave;
  final bool active;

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
  String _paymentMode = defaultPaymentMode;
  int? _selectedCustomerId;
  bool _loadingCustomers = true;
  bool _saving = false;
  final _validationKey = GlobalKey();
  Object? _validationTarget;
  String? _validationMessage;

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
  Set<String> get syncTables =>
      const {'wholesalers', 'local_bills', 'bangles', 'box_inventory'};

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
  void didUpdateWidget(covariant AdminBillScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _reloadBilling();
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
      final stock = await DbHelper.instance.getAll(includeEmbeddings: false);
      final inventories = await DbHelper.instance.getBoxInventories();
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
    final type = _customerType;
    if (_customers.isEmpty) setState(() => _loadingCustomers = true);
    try {
      final customers = await DbHelper.instance.getBillCustomers(type);
      if (!mounted || type != _customerType) return;
      setState(() {
        _customers = customers;
        if (!_customers
            .any((customer) => customer['id'] == _selectedCustomerId)) {
          _selectedCustomerId = null;
        }
        _loadingCustomers = false;
      });
    } catch (error) {
      if (!mounted || type != _customerType) return;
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
    setState(() {
      _lines.add(line);
      _validationTarget = null;
    });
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
    setState(() {
      _lines.remove(line);
      _validationTarget = null;
    });
    line.dispose();
  }

  void _refreshTotal() {
    if (mounted) setState(() => _validationTarget = null);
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
    setState(() {
      line.bangle = selected;
      _validationTarget = null;
    });
    line.sets.text = '0';
    line.boxes.text = '0';
  }

  Future<void> _changeCustomerType(String? type) async {
    if (type == null || type == _customerType) return;
    setState(() {
      _validationTarget = null;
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
      if (mounted) {
        setState(() {
          _selectedCustomerId = id;
          _validationTarget = null;
        });
        if (_customerType == 'wholesaler') {
          await syncAndReload(_reloadBilling, waitForCurrent: true);
        }
      }
    } catch (error) {
      if (mounted) {
        _showMessage('Could not save customer: $error', isError: true);
      }
    }
  }

  Future<void> _chooseBangle() async {
    final stock = await DbHelper.instance.getAll(includeEmbeddings: false);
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
      _showValidation(
        'customer',
        'Select a ${_customerType == 'retail' ? 'retailer' : 'wholesaler'}.',
      );
      return;
    }
    if (_lines.isEmpty) {
      _showValidation('items', 'Add at least one bangle to the bill.');
      return;
    }
    for (final line in _lines) {
      final sets = int.tryParse(line.sets.text.trim());
      final boxes = int.tryParse(line.boxes.text.trim());
      final unitPrice = double.tryParse(line.unitPrice.text.trim());
      if (line.boxInventory case final inventory?) {
        if (!inventory.configured) {
          _showValidation(line, 'Staff must enter this box’s contents first.');
          return;
        }
        if (sets == null ||
            sets < 1 ||
            unitPrice == null ||
            !unitPrice.isFinite ||
            unitPrice < 0) {
          _showValidation(
            sets == null || sets < 1 ? line.sets : line.unitPrice,
            'Enter a valid quantity and price.',
          );
          return;
        }
        if (line.saleMode == 'box' && sets > inventory.sealedBoxes) {
          _showValidation(
            line.sets,
            'Only ${inventory.sealedBoxes} sealed boxes are available.',
          );
          return;
        }
        if (line.saleMode == 'loose' &&
            (line.variantColor == null || line.variantSize == null)) {
          _showValidation(line, 'Choose the loose-set colour and size.');
          return;
        }
        continue;
      }
      if (sets == null ||
          sets < 0 ||
          boxes == null ||
          boxes < 0 ||
          sets + boxes < 1) {
        _showValidation(line.sets,
            'Enter at least one set or box for ${line.bangle.color}.');
        return;
      }
      if (sets > line.bangle.sets || boxes > line.bangle.boxes) {
        _showValidation(
          line.sets,
          'Available for ${line.bangle.color}: ${line.bangle.sets} sets and ${line.bangle.boxes} boxes.',
        );
        return;
      }
      if (unitPrice == null || !unitPrice.isFinite || unitPrice < 0) {
        _showValidation(line.unitPrice,
            'Enter a valid selling price for ${line.bangle.color}.');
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
      _showValidation(_discountPercent, 'Enter a discount between 0 and 100%.');
      return;
    }
    if (paidAmount == null ||
        !paidAmount.isFinite ||
        paidAmount < 0 ||
        paidAmount > _total) {
      _showValidation(
        _paidAmount,
        'Enter a paid amount between ₹0 and ${_formatAmount(_total)}.',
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
        paymentMode: _paymentMode,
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
      unawaited(syncAndReload(_reloadBilling, waitForCurrent: true));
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

  Future<void> _reloadBilling() async {
    await _loadStock();
    if (mounted) await _loadCustomers();
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? STTokens.danger : STTokens.primary,
        ),
      );
  }

  void _showValidation(Object target, String message) {
    setState(() {
      _validationTarget = target;
      _validationMessage = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final fieldContext = _validationKey.currentContext;
      if (fieldContext != null) {
        Scrollable.ensureVisible(fieldContext,
            alignment: 0.7, duration: const Duration(milliseconds: 180));
      }
    });
  }

  Widget _validationFor(Object target) {
    if (_validationTarget != target) return const SizedBox.shrink();
    return Padding(
      key: _validationKey,
      padding: const EdgeInsets.only(top: STTokens.space4),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _validationMessage!,
          style: const TextStyle(color: STTokens.danger),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRetail = _customerType == 'retail';
    return Scaffold(
      body: Column(
        children: [
          STHeader(
            eyebrow: 'Admin',
            title: 'New bill',
            actions: [
              if (ModalRoute.of(context)?.canPop ?? false)
                STHeaderAction(
                  icon: Icons.arrow_back,
                  tooltip: 'Back',
                  onPressed: () => Navigator.maybePop(context),
                ),
              STHeaderAction(
                icon: Icons.history,
                tooltip: 'Bill history',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BillHistoryScreen()),
                ),
              ),
              STHeaderAction.control(
                control: SyncButton(
                  color: STTokens.surface,
                  onSync: () => syncAndReload(_reloadBilling),
                  busy: syncing,
                ),
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => refreshLocalThenSync(_reloadBilling),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(STTokens.space16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    STSegmented(
                      options: const ['Wholesaler', 'Retail'],
                      index: isRetail ? 1 : 0,
                      onChanged: (index) => _changeCustomerType(
                        index == 0 ? 'wholesaler' : 'retail',
                      ),
                    ),
                    const SizedBox(height: STTokens.space12),
                    Row(
                      children: [
                        Expanded(child: _customerPicker(isRetail)),
                        const SizedBox(width: STTokens.space8),
                        SizedBox(
                          height: STTokens.filledButtonHeight,
                          child: OutlinedButton(
                            onPressed: _addCustomer,
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: STTokens.primary),
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.all(
                                    Radius.circular(STTokens.radiusMd)),
                              ),
                            ),
                            child: const Text('Add'),
                          ),
                        ),
                      ],
                    ),
                    _validationFor('customer'),
                    const SizedBox(height: STTokens.space12),
                    for (final line in _lines)
                      Padding(
                        key: ObjectKey(line),
                        padding:
                            const EdgeInsets.only(bottom: STTokens.space12),
                        child: _billLineCard(line),
                      ),
                    STDashedCard(
                      padding: EdgeInsets.zero,
                      borderColor: STTokens.primary,
                      child: TextButton.icon(
                        onPressed: _chooseBangle,
                        style: TextButton.styleFrom(
                          minimumSize:
                              const Size.fromHeight(STTokens.textButtonHeight),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add more bangles'),
                      ),
                    ),
                    _validationFor('items'),
                    const SizedBox(height: STTokens.space12),
                    _totalCard(),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton(
                onPressed: _saving ? null : _createBill,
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

  Widget _customerPicker(bool isRetail) => _select<int>(
        value: _selectedCustomerId,
        hint: isRetail ? 'Choose retailer' : 'Choose wholesaler',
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
            : (id) => setState(() {
                  _selectedCustomerId = id;
                  _validationTarget = null;
                }),
      );

  Widget _select<T>({
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
    String? label,
    String? hint,
  }) =>
      SizedBox(
        height: STTokens.searchFieldHeight,
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: label,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: STTokens.space12),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              isDense: true,
              icon: const Icon(Icons.expand_more, color: STTokens.inkSoft),
              hint: hint == null
                  ? null
                  : Text(hint, overflow: TextOverflow.ellipsis),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      );

  Widget _billLineCard(_BillLine line) {
    final bangle = line.bangle;
    final inventory = line.boxInventory;
    const stockStyle = TextStyle(
      color: STTokens.inkSoft,
      fontSize: STTokens.stockSubtitleSize,
    );
    return STCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(STTokens.radiusSm),
                child: BangleImage(
                  path: bangle.imagePath,
                  remotePath: bangle.imageRemotePath,
                  bangleId: bangle.id,
                  width: 56,
                  height: 56,
                  thumbnail: true,
                ),
              ),
              const SizedBox(width: STTokens.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${bangle.type} · ${bangle.color} · ${bangle.size}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: STTokens.mediumWeight,
                      ),
                    ),
                    Text(
                      'In stock: ${bangle.sets} sets · ${inventory?.sealedBoxes ?? bangle.boxes} boxes',
                      style: stockStyle,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove bangle',
                onPressed: () => _removeLine(line),
                icon: const Icon(Icons.close, color: STTokens.inkSoft),
              ),
            ],
          ),
          const SizedBox(height: STTokens.space12),
          if (inventory != null) ...[
            _select<String>(
              value: line.saleMode,
              label: 'Sell as',
              items: const [
                DropdownMenuItem(value: 'loose', child: Text('Loose set')),
                DropdownMenuItem(value: 'box', child: Text('Whole box')),
              ],
              onChanged: (value) => setState(() {
                line.saleMode = value ?? 'loose';
                line.sets.text = '0';
                _validationTarget = null;
              }),
            ),
            if (line.saleMode == 'loose') ...[
              const SizedBox(height: STTokens.space12),
              _select<String>(
                value: line.selectedVariantKey(inventory),
                label: 'Set colour and size',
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
                  _validationTarget = null;
                }),
              ),
              Text(
                'Open boxes: ${inventory.totalOpenBoxes}. '
                'Sealed boxes: ${inventory.sealedBoxes}',
                style: stockStyle,
              ),
              for (final open in inventory.openBoxes)
                Text(
                  'Open ${open.id.substring(0, 6)}: ${open.contents.where((c) => (c.remainingSets ?? 0) > 0).map((c) => '${c.color} ${c.size} × ${c.remainingSets}').join(', ')}',
                  style: stockStyle,
                ),
            ],
            _validationFor(line),
            const SizedBox(height: STTokens.space8),
            _stepper(line.saleMode == 'loose' ? 'Sets' : 'Boxes', line.sets),
          ] else ...[
            _select<int>(
              value: bangle.id,
              label: 'Colour',
              items: [
                for (final variant in _colorVariants(line))
                  DropdownMenuItem(
                    value: variant.id!,
                    child: Text(variant.color),
                  ),
              ],
              onChanged: (id) => _selectColor(line, id),
            ),
            const SizedBox(height: STTokens.space8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _stepper('Sets', line.sets)),
                const SizedBox(width: STTokens.space8),
                Expanded(child: _stepper('Boxes', line.boxes)),
              ],
            ),
          ],
          _validationFor(line.sets),
          const SizedBox(height: STTokens.space12),
          _priceField(line.unitPrice, label: 'Line price', rupees: true),
          _validationFor(line.unitPrice),
          const SizedBox(height: STTokens.space4),
          Text(
            'Line total ${_formatAmount(line.total)}',
            style: const TextStyle(
              color: STTokens.primary,
              fontWeight: STTokens.mediumWeight,
              fontSize: STTokens.stockSubtitleSize,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepper(String label, TextEditingController controller) {
    final value = int.tryParse(controller.text) ?? 0;
    return STStepper(
      label: label,
      labelAbove: true,
      value: value,
      valueEditor: Semantics(
        label: label,
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: STTokens.ink,
            fontWeight: STTokens.boldWeight,
          ),
          decoration: const InputDecoration(
            filled: false,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: STTokens.space8),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: STTokens.accent),
            ),
          ),
        ),
      ),
      onMinus: () {
        if (value > 0) controller.text = '${value - 1}';
      },
      onPlus: () => controller.text = '${value + 1}',
    );
  }

  Widget _priceField(
    TextEditingController controller, {
    String? label,
    bool rupees = false,
  }) =>
      SizedBox(
        height: STTokens.searchFieldHeight,
        child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          decoration: InputDecoration(
            labelText: label,
            hintText: '0',
            prefixText: rupees ? '₹ ' : null,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: STTokens.space12),
          ),
        ),
      );

  Widget _totalCard() {
    const amountStyle = TextStyle(fontWeight: STTokens.boldWeight);
    return STCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_customerType == 'retail')
            _summaryRow(
                'Total', Text(_formatAmount(_subtotal), style: amountStyle))
          else ...[
            _summaryRow(
                'Subtotal', Text(_formatAmount(_subtotal), style: amountStyle)),
            const SizedBox(height: STTokens.space8),
            _summaryRow(
                'Discount %',
                SizedBox(
                  width: 110,
                  child: Semantics(
                    label: 'Discount %',
                    child: _priceField(_discountPercent),
                  ),
                )),
            _validationFor(_discountPercent),
            const SizedBox(height: STTokens.space8),
            _summaryRow(
                'Paid',
                SizedBox(
                  width: 110,
                  child: Semantics(
                    label: 'Paid',
                    child: _priceField(_paidAmount, rupees: true),
                  ),
                )),
            _validationFor(_paidAmount),
            const SizedBox(height: STTokens.space8),
            _summaryRow(
                'Payment mode',
                SizedBox(
                  width: 110,
                  child: _select<String>(
                    value: _paymentMode,
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'online', child: Text('Online')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _paymentMode = value);
                    },
                  ),
                )),
            const Divider(height: 18),
            _summaryRow(
              'Due',
              Text(
                _formatAmount(_due),
                style: const TextStyle(
                  color: STTokens.danger,
                  fontFamily: STTokens.amountFont,
                  fontVariations: [FontVariation('wght', 700)],
                  fontSize: 20,
                  fontWeight: STTokens.boldWeight,
                ),
              ),
              labelStyle: amountStyle,
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(String label, Widget value, {TextStyle? labelStyle}) =>
      Row(
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          value,
        ],
      );

  double _roundCurrency(double value) => (value * 100).round() / 100;

  String _formatAmount(double value) => formatIndianMoney(value);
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
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      title: Text('Add ${widget.customerLabel.toLowerCase()}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
