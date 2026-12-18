import 'package:intl/intl.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../utils/amount_entry.dart';
import '../../services/phone_number.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../models/bangle.dart';
import '../../models/box_inventory.dart';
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
  final _transportationCharge = TextEditingController(text: '0');
  final _packingCharge = TextEditingController(text: '0');
  List<Map<String, Object?>> _customers = [];
  List<Bangle> _stock = [];
  final Map<int, BoxInventory> _boxInventories = {};
  String _customerType = 'wholesaler';
  String _paymentMode = defaultPaymentMode;
  DateTime? _expectedDate;
  int? _selectedCustomerId;
  bool _choosingCustomer = false;
  Future<double?>? _previousDue;

  Map<String, Object?>? get _selectedCustomer => _customers
      .where((customer) => customer['id'] == _selectedCustomerId)
      .firstOrNull;

  Future<double?> _readPreviousDue(int wholesalerId) async {
    final balances = await DbHelper.instance.getWholesalerTotals([
      {'id': wholesalerId},
    ]);
    return balances[wholesalerId]?.due;
  }

  void _refreshPreviousDue() {
    final id = _selectedCustomer?['wholesaler_id'] as int?;
    _previousDue = id == null ? null : _readPreviousDue(id);
  }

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
  double _charge(TextEditingController controller) {
    final value = double.tryParse(controller.text.trim());
    return value != null && value.isFinite && value >= 0 ? _roundCurrency(value) : 0;
  }

  double get _billTotal => _total + (_customerType == 'wholesaler'
      ? _charge(_transportationCharge) + _charge(_packingCharge) : 0);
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
    _transportationCharge.addListener(_refreshTotal);
    _packingCharge.addListener(_refreshTotal);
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
    _transportationCharge.dispose();
    _packingCharge.dispose();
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
        _refreshPreviousDue();
      });
    } catch (error) {
      if (!mounted || type != _customerType) return;
      setState(() => _loadingCustomers = false);
      _showMessage('Could not load customers: $error', isError: true);
    }
  }

  void _addLine(Bangle bangle, {_BillLine? from}) {
    final inventory = _boxInventories[bangle.id];
    final line = _newLine(bangle);
    if (inventory != null) {
      final defaultWholeBundle = from == null &&
          inventory.isBundle &&
          !inventory.isWholeOnly &&
          _customerType == 'wholesaler' &&
          inventory.sealedBoxes > 0 &&
          !_lines.any((other) => other.bangle.id == bangle.id);
      if (defaultWholeBundle) {
        line.saleMode = 'box';
      }
      final candidates = inventory.variants
          .where((variant) =>
              inventory.availableFor(variant,
                      reservedBoxes: _reservedBoxes(line)) > 0 &&
              !_lines.any((other) =>
                  other.bangle.id == bangle.id &&
                  other.saleMode == 'loose' &&
                  other.variantColor == variant.color &&
                  other.variantSize == variant.size));
      final variant = candidates
              .where((variant) => inventory.remainingFor(variant) > 0)
              .firstOrNull ??
          candidates.firstOrNull;
      if (defaultWholeBundle) {
        line.variantColor = inventory.variants.first.color;
        line.variantSize = inventory.variants.first.size;
      } else if (variant != null) {
        line.variantColor = variant.color;
        line.variantSize = variant.size;
      } else if (from == null &&
          inventory.sealedBoxes > 0 &&
          !_lines.any((other) =>
              other.bangle.id == bangle.id && other.saleMode == 'box')) {
        line.saleMode = 'box';
      } else if (_lines.any((other) => other.bangle.id == bangle.id)) {
        line.dispose();
        _showValidation(from ?? 'items',
            'All available colour and size variants are already on this bill.');
        return;
      }
    } else if (_lines.any((other) => other.bangle.id == bangle.id)) {
      line.dispose();
      _showValidation(
          'items', '${bangle.color} · ${bangle.size} is already on this bill.');
      return;
    }
    setState(() {
      _lines.add(line);
      _validationTarget = null;
    });
  }

  bool _hasVariant(_BillLine line, String mode, String? color, String? size) =>
      _lines.any((other) =>
          !identical(other, line) &&
          other.bangle.id == line.bangle.id &&
          other.saleMode == mode &&
          (mode == 'box' ||
              (other.variantColor == color && other.variantSize == size)));

  int _reservedBoxes(_BillLine line) => _lines
      .where((other) =>
          other.bangle.id == line.bangle.id && other.saleMode == 'box')
      .fold(0, (total, other) => total + (int.tryParse(other.sets.text) ?? 0));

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
      if (bangle.type == line.bangle.type &&
          bangle.size == line.bangle.size &&
          !_boxInventories.containsKey(bangle.id)) {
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
    if (_lines.any((other) => other.bangle.id == selected.id)) {
      _showValidation(line,
          '${selected.color} · ${selected.size} is already on this bill.');
      return;
    }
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
      _choosingCustomer = false;
      _previousDue = null;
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
          _choosingCustomer = false;
          _refreshPreviousDue();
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
      sheetAnimationStyle: STTokens.sheetMotion(context),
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
                          _boxInventories[bangle.id]?.isBundle == true
                              ? '${bangle.size} · ${bangle.sets} individual boxes · '
                                  '${_boxInventories[bangle.id]!.sealedBoxes} sealed bundles'
                              : '${bangle.size} · ${bangle.sets} sets · '
                                  '${_boxInventories[bangle.id]?.sealedBoxes ?? bangle.boxes} boxes',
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

  Future<void> _pickExpectedDate() async {
    final now = kolkataDate(DateTime.now());
    final today = DateTime(now.year, now.month, now.day);
    final selected = _expectedDate;
    final date = await showDatePicker(
      context: context,
      initialDate:
          selected == null || selected.isBefore(today) ? today : selected,
      firstDate: today,
      lastDate: DateTime(today.year + 10, 12, 31),
    );
    if (mounted && date != null) setState(() => _expectedDate = date);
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
      final unitPrice = parseAmountOrZero(line.unitPrice.text);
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
            'Only ${inventory.sealedBoxes} sealed '
            '${inventory.isBundle ? 'bundles' : 'boxes'} are available.',
          );
          return;
        }
        if (_hasVariant(
            line, line.saleMode, line.variantColor, line.variantSize)) {
          _showValidation(line,
              'This variant is already on the bill. Increase its quantity there.');
          return;
        }
        if (line.saleMode == 'loose') {
          final variant = inventory.variants
              .where((variant) =>
                  variant.color == line.variantColor &&
                  variant.size == line.variantSize)
              .firstOrNull;
          if (variant == null) {
            _showValidation(
                line,
                inventory.isBundle
                    ? 'Choose the box size.'
                    : 'Choose the loose-set colour and size.');
            return;
          }
          final available = inventory.availableFor(variant,
              reservedBoxes: _reservedBoxes(line));
          if (sets > available) {
            _showValidation(
                line.sets,
                inventory.isBundle
                    ? 'Only $available ${variant.size} boxes are available.'
                    : 'Only $available sets of ${variant.color} · ${variant.size} are available.');
            return;
          }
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
        ? parseAmountOrZero(_discountPercent.text)
        : 0.0;
    final paidAmount = _customerType == 'wholesaler'
        ? parseAmountOrZero(_paidAmount.text)
        : 0.0;
    if (discountPercent == null ||
        !discountPercent.isFinite ||
        discountPercent < 0 ||
        discountPercent > 100) {
      _showValidation(_discountPercent, 'Enter a discount between 0 and 100%.');
      return;
    }
    if (_customerType == 'wholesaler') {
      for (final controller in [_transportationCharge, _packingCharge]) {
        final value = parseAmountOrZero(controller.text);
        if (value == null || !value.isFinite || value < 0) {
          _showValidation(controller, 'Enter a valid non-negative charge.');
          return;
        }
      }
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

    if (_customerType == 'retail' && _total <= 0) {
      _showValidation(_lines.first.unitPrice,
          'Enter a price so the retail total is greater than zero.');
      return;
    }

    setState(() => _saving = true);
    try {
      if (_customerType == 'retail') {
        final method = _paymentMode == 'online' ? 'online' : 'in cash';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confirm retail payment'),
            content: Text('Did you receive ${_formatAmount(_total)} $method?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create paid bill'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      final billId = await DbHelper.instance.saveBill(
        customerId: _selectedCustomerId!,
        customerType: _customerType,
        discountPercent: discountPercent,
        transportationCharge: _customerType == 'wholesaler' ? _charge(_transportationCharge) : 0,
        packingCharge: _customerType == 'wholesaler' ? _charge(_packingCharge) : 0,
        paidAmount: paidAmount,
        paymentMode: _paymentMode,
        expectedDate: _customerType == 'wholesaler' ? _expectedDate : null,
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
                'sets': !inventory.isBundle && line.saleMode == 'loose'
                    ? int.parse(line.sets.text.trim())
                    : 0,
                'boxes': inventory.isBundle || line.saleMode == 'box'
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
          _expectedDate = null;
        });
        _discountPercent.text = '0';
        _paidAmount.text = '0';
        _transportationCharge.text = '0';
        _packingCharge.text = '0';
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
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const BillHistoryScreen()),
                  );
                  if (mounted) await _reloadBilling();
                },
              ),
              STHeaderAction.control(
                control: SyncButton(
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
                    const STSectionLabel('Customer'),
                    const SizedBox(height: STTokens.space8),
                    STSegmented(
                      options: const ['Wholesaler', 'Retail'],
                      index: isRetail ? 1 : 0,
                      onChanged: (index) => _changeCustomerType(
                        index == 0 ? 'wholesaler' : 'retail',
                      ),
                    ),
                    const SizedBox(height: STTokens.space12),
                    if (_selectedCustomer case final customer?
                        when !_choosingCustomer)
                      _customerCard(customer, isRetail)
                    else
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
                    if (!isRetail) ...[
                      const SizedBox(height: STTokens.space8),
                      Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                          onPressed: _pickExpectedDate,
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(_expectedDate == null
                              ? 'Expected date (optional)'
                              : 'Expected: ${DateFormat.yMMMd().format(_expectedDate!)}'),
                        )),
                        if (_expectedDate != null)
                          IconButton(
                              tooltip: 'Clear expected date',
                              icon: const Icon(Icons.close),
                              onPressed: () =>
                                  setState(() => _expectedDate = null)),
                      ]),
                    ],
                    const SizedBox(height: STTokens.space20),
                    const STSectionLabel('Items'),
                    const SizedBox(height: STTokens.space8),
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
                          minimumSize: const Size.fromHeight(46),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add more bangles'),
                      ),
                    ),
                    _validationFor('items'),
                    if (_lines.isNotEmpty) _variantSummary(),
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

  Widget _customerCard(Map<String, Object?> customer, bool isRetail) {
    final name = (customer['name'] as String).trim();
    return STCard(
      borderColor: STTokens.primary,
      padding: const EdgeInsets.all(STTokens.space12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: STTokens.tint,
            foregroundColor: STTokens.primary,
            child:
                Text(name.isEmpty ? '?' : name.characters.first.toUpperCase()),
          ),
          const SizedBox(width: STTokens.space8),
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: const TextStyle(fontWeight: STTokens.mediumWeight)),
              if (!isRetail)
                FutureBuilder<double?>(
                  key: ValueKey(customer['id']),
                  future: _previousDue,
                  builder: (context, snapshot) => Text(
                    snapshot.hasData
                        ? 'Previous due ${_formatAmount(snapshot.data!)}'
                        : snapshot.hasError
                            ? 'Previous due unavailable'
                            : 'Previous due',
                    style: const TextStyle(
                        color: STTokens.inkSoft,
                        fontFeatures: STTokens.numberFeatures),
                  ),
                ),
            ],
          )),
          TextButton(
              onPressed: () => setState(() => _choosingCustomer = true),
              child: const Text('Change')),
        ],
      ),
    );
  }

  Widget _customerPicker(bool isRetail) => STSelectField<int>(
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
                  _choosingCustomer = false;
                  _refreshPreviousDue();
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
    final variantKey =
        inventory == null ? null : line.selectedVariantKey(inventory);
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
                      '${bangle.color} · ${bangle.type} · ${bangle.size}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: STTokens.mediumWeight,
                      ),
                    ),
                    Text(
                      inventory?.isBundle == true
                          ? 'In stock: ${bangle.sets} individual boxes · '
                              '${inventory!.sealedBoxes} sealed bundles'
                          : 'In stock: ${bangle.sets} sets · '
                              '${inventory?.sealedBoxes ?? bangle.boxes} boxes',
                      style: stockStyle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: STTokens.space4),
              SizedBox(
                width: 110,
                child:
                    _priceField(line.unitPrice, label: 'Price', rupees: true),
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
              items: [
                if (inventory.isBundle || inventory.variants.any((v) => v.setsPerBox > 0)) DropdownMenuItem(
                  value: 'loose',
                  child: Text(inventory.isBundle
                      ? (inventory.isWholeOnly ? 'Whole box' : 'Open bundle · single box')
                      : 'Loose set'),
                ),
                if (inventory.sealedBoxes > 0 || line.saleMode == 'box') DropdownMenuItem(
                  value: 'box',
                  child: Text(
                      inventory.isBundle ? 'Whole 20-box bundle' : 'Whole box'),
                ),
              ],
              onChanged: (value) {
                if (value == null || value == line.saleMode) return;
                if (_hasVariant(
                    line, value, line.variantColor, line.variantSize)) {
                  _showValidation(line, 'This variant is already on the bill.');
                  return;
                }
                setState(() {
                  line.saleMode = value;
                  line.sets.text = '0';
                  _validationTarget = null;
                });
              },
            ),
            if (line.saleMode == 'loose') ...[
              const SizedBox(height: STTokens.space12),
              _select<String>(
                value: variantKey,
                label: inventory.isBundle ? 'Box colour and size' : 'Set colour and size',
                items: [
                  for (final variant in inventory.variants)
                    DropdownMenuItem(
                      value: '${variant.color}|${variant.size}',
                      enabled:
                          '${variant.color}|${variant.size}' == variantKey ||
                              inventory.availableFor(variant,
                                      reservedBoxes: _reservedBoxes(line)) >
                                  0,
                      child: Text('${variant.color} · ${variant.size}'),
                    ),
                ],
                onChanged: (value) {
                  if (value == null || value == variantKey) return;
                  final selected = inventory.variants.firstWhere(
                    (variant) => '${variant.color}|${variant.size}' == value,
                  );
                  if (_hasVariant(
                      line, 'loose', selected.color, selected.size)) {
                    _showValidation(line,
                        '${selected.color} · ${selected.size} is already on this bill.');
                    return;
                  }
                  setState(() {
                    line.variantColor = selected.color;
                    line.variantSize = selected.size;
                    line.sets.text = '0';
                    _validationTarget = null;
                  });
                },
              ),
              Text(
                '${inventory.isWholeOnly ? 'Whole box stock' : inventory.isBundle ? 'Open bundles' : 'Open boxes'}: '
                '${inventory.totalOpenBoxes}. '
                '${inventory.isBundle ? 'Sealed bundles' : 'Sealed boxes'}: '
                '${inventory.sealedBoxes}',
                style: stockStyle,
              ),
              for (final open in inventory.openBoxes)
                Text(
                  '${inventory.isBundle ? 'Open bundle' : 'Open box'} '
                  '${open.id.substring(0, 6)}: '
                  '${open.contents.where((c) => (c.remainingSets ?? 0) > 0).map((c) => '${c.color} ${c.size} × ${c.remainingSets} ${inventory.isBundle ? 'boxes' : 'sets'}').join(', ')}',
                  style: stockStyle,
                ),
            ],
            const SizedBox(height: STTokens.space8),
            _stepper(
              line.saleMode == 'loose'
                  ? (inventory.isBundle ? 'Individual boxes' : 'Sets')
                  : (inventory.isBundle ? 'Bundles' : 'Boxes'),
              line.sets,
            ),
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
          _validationFor(line),
          _validationFor(line.sets),
          const SizedBox(height: STTokens.space12),
          Align(
            alignment: Alignment.centerRight,
            child: Text.rich(TextSpan(children: [
              const TextSpan(text: 'Line total ', style: stockStyle),
              TextSpan(
                  text: _formatAmount(line.total),
                  style: const TextStyle(
                    color: STTokens.primary,
                    fontWeight: STTokens.boldWeight,
                    fontSize: STTokens.stockTitleSize,
                    fontFeatures: STTokens.numberFeatures,
                  )),
            ])),
          ),
          _validationFor(line.unitPrice),
          if (inventory != null &&
              inventory.configured &&
              _lines.lastWhere((other) => other.bangle.id == bangle.id) == line)
            TextButton.icon(
              onPressed: () => _addLine(bangle, from: line),
              icon: const Icon(Icons.add),
              label: const Text('Add another colour / size'),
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
          onTap: () => clearZeroAmount(controller),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          decoration: InputDecoration(
            labelText: label,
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
          if (_customerType == 'retail') ...[
            _summaryRow(
                'Total', Text(_formatAmount(_subtotal), style: amountStyle)),
            const SizedBox(height: STTokens.space8),
            _paymentModeRow(),
            const SizedBox(height: STTokens.space8),
            const Text('Create bill only after receiving full payment.',
                style: TextStyle(color: STTokens.inkSoft)),
          ] else ...[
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
            for (final charge in [('Transportation charge', _transportationCharge), ('Packing charge', _packingCharge)]) ...[
              const SizedBox(height: STTokens.space8),
              _summaryRow(charge.$1, SizedBox(width: 110, child: Semantics(label: charge.$1, child: _priceField(charge.$2, rupees: true)))),
              _validationFor(charge.$2),
            ],
            _summaryRow('Bill total', Text(_formatAmount(_billTotal), style: amountStyle)),
            const Text('Charges are bill-only. Paid and due refer to product revenue.', style: TextStyle(color: STTokens.inkSoft)),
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
            _paymentModeRow(),
            const Divider(height: 18),
            _summaryRow(
              'Due',
              Text(
                _formatAmount(_due),
                style: const TextStyle(
                  color: STTokens.danger,
                  fontSize: 22,
                  fontFeatures: STTokens.numberFeatures,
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

  Widget _variantSummary() {
    var sets = 0;
    var boxes = 0;
    var bundles = 0;
    final breakdown = <String>[];
    for (final line in _lines) {
      final setCount = int.tryParse(line.sets.text) ?? 0;
      final boxCount = int.tryParse(line.boxes.text) ?? 0;
      final wholeBox = line.boxInventory != null && line.saleMode == 'box';
      final bundle = line.boxInventory?.isBundle == true;
      if (bundle) {
        if (wholeBox) {
          bundles += setCount;
        } else {
          boxes += setCount;
        }
      } else {
        sets += wholeBox ? 0 : setCount;
        boxes += wholeBox ? setCount : boxCount;
      }
      if (setCount + boxCount == 0) continue;
      final variant = line.boxInventory == null
          ? '${line.bangle.color} · ${line.bangle.size}'
          : wholeBox
              ? (bundle ? '20-box bundle' : 'Assorted box')
              : '${line.variantColor ?? ''} · ${line.variantSize ?? ''}';
      final quantityLabel = bundle
          ? '$setCount ${wholeBox ? 'bundles' : 'boxes'}'
          : wholeBox
              ? '$setCount boxes'
              : '$setCount sets, $boxCount boxes';
      breakdown.add('$variant · $quantityLabel · ${_formatAmount(line.total)}');
    }
    return Padding(
      padding: const EdgeInsets.only(top: STTokens.space12),
      child: STCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$sets sets · $boxes boxes · $bundles bundles',
            style: const TextStyle(fontWeight: STTokens.boldWeight)),
        for (final entry in breakdown)
          Text(entry, style: const TextStyle(color: STTokens.inkSoft)),
        Text('Bill total ${_formatAmount(_billTotal)}'),
      ])),
    );
  }

  Widget _paymentModeRow() => _summaryRow(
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
      ));

  Widget _summaryRow(String label, Widget value, {TextStyle? labelStyle}) =>
      Row(
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          Flexible(
              flex: 2,
              child: Align(alignment: Alignment.centerRight, child: value)),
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
      if (inventory.variants
          .any((v) => v.color == variantColor && v.size == variantSize)) {
        return '$variantColor|$variantSize';
      }
      return null;
    }
    final available = inventory.variants
        .where((variant) => inventory.availableFor(variant) > 0)
        .firstOrNull;
    if (available == null) return null;
    variantColor = available.color;
    variantSize = available.size;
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
                _textField(_phone, 'Phone', phoneNumber: true),
                _textField(_address, 'Address'),
              ] else
                _textField(_phone, 'Phone', phoneNumber: true),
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
    bool phoneNumber = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          controller: controller,
          keyboardType: phoneNumber ? TextInputType.number : null,
          inputFormatters: phoneNumber ? phoneNumberFormatters : null,
          decoration: InputDecoration(labelText: label),
          validator: phoneNumber
              ? validateOptionalPhone
              : required
                  ? (value) => value == null || value.trim().isEmpty
                      ? 'Enter $label'
                      : null
                  : null,
        ),
      );
}
