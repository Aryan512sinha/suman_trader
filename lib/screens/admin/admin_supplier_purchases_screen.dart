import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/supplier_purchase_repository.dart';
import '../../utils/amount_entry.dart';
import '../../services/phone_number.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../sync/sync_reload_mixin.dart';

class AdminSupplierPurchasesScreen extends StatefulWidget {
  const AdminSupplierPurchasesScreen({super.key, this.active = true});

  final bool active;

  @override
  State<AdminSupplierPurchasesScreen> createState() =>
      _AdminSupplierPurchasesScreenState();
}

class _AdminSupplierPurchasesScreenState
    extends State<AdminSupplierPurchasesScreen>
    with SyncAndReloadMixin<AdminSupplierPurchasesScreen> {
  static const _repository = SupplierPurchaseRepository();
  final _searchController = TextEditingController();
  List<Map<String, Object?>> _purchases = [];
  List<Map<String, Object?>> _filtered = [];
  bool _loading = true;
  String _search = '';

  @override
  Set<String> get syncTables =>
      const {'supplier_purchases', 'supplier_purchase_payments'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminSupplierPurchasesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      _purchases = await _repository.getPurchases();
      _applySearch();
      if (mounted) setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack('Could not load purchases: $error', error: true);
    }
  }

  void _applySearch() {
    _filtered = _purchases.where((purchase) {
      final values = [
        purchase['firm_name'],
        purchase['location'],
        purchase['phone'],
        purchase['bangle_description'],
      ];
      return values.any(
          (value) => (value as String? ?? '').toLowerCase().contains(_search));
    }).toList();
  }

  String _date(int? ms) => ms == null
      ? 'Not delivered yet'
      : DateFormat('dd MMM yyyy')
          .format(DateTime.fromMillisecondsSinceEpoch(ms));

  String _money(Object? value) =>
      formatIndianMoney((value as num?)?.toDouble() ?? 0);

  Future<void> _addPurchase() async {
    final suppliers = <String, Map<String, Object?>>{};
    for (final purchase in _purchases) {
      suppliers.putIfAbsent(
          SupplierPurchaseRepository.supplierKey(purchase), () => purchase);
    }
    final data = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: STTokens.sheetMotion(context),
      builder: (_) => _SupplierPurchaseFormSheet(suppliers: suppliers),
    );
    if (data == null || !mounted) return;
    try {
      await _repository.addPurchase(
        firmName: data['firm_name'] as String,
        location: data['location'] as String?,
        phone: data['phone'] as String?,
        bangleDescription: data['bangle_description'] as String,
        quantity: data['quantity'] as int,
        totalAmount: data['total_amount'] as double,
        initiallyPaid: data['initially_paid'] as double,
        paymentMode: data['payment_mode'] as String,
        deliveredAt: data['delivered_at'] as int?,
        existingSupplierKey: data['supplier_key'] as String?,
      );
      if (mounted) await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not save purchase: $error', error: true);
    }
  }

  Future<void> _recordPayment(Map<String, Object?> purchase) async {
    final result = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: STTokens.sheetMotion(context),
      builder: (_) => _SupplierPaymentSheet(
        due: (purchase['due_amount'] as num).toDouble(),
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _repository.recordPayment(
        purchaseId: purchase['id'] as int,
        amount: result['amount'] as double,
        mode: result['mode'] as String,
        paidOn: result['paid_on'] as int,
      );
      if (mounted) await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not record payment: $error', error: true);
    }
  }

  Future<void> _setDeliveryDate(Map<String, Object?> purchase) async {
    final existing = purchase['delivered_at'] as int?;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: existing == null
          ? now
          : DateTime.fromMillisecondsSinceEpoch(existing),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 20),
    );
    if (picked == null || !mounted) return;
    try {
      await _repository.setDeliveredAt(
        purchaseId: purchase['id'] as int,
        deliveredAt: DateTime(picked.year, picked.month, picked.day)
            .millisecondsSinceEpoch,
      );
      if (mounted) await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not update delivery date: $error', error: true);
    }
  }

  Future<void> _showPaymentHistory(Map<String, Object?> purchase) async {
    try {
      final payments =
          await _repository.getPaymentHistory(purchase['id'] as int);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        sheetAnimationStyle: STTokens.sheetMotion(context),
        builder: (_) => _PurchaseHistorySheet(
          firmName: purchase['firm_name'] as String,
          payments: payments,
        ),
      );
    } catch (error) {
      if (mounted) snack('Could not load payment history: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: STTokens.bg,
      body: RefreshIndicator(
        onRefresh: () => refreshLocalThenSync(_load),
        color: STTokens.primary,
        backgroundColor: STTokens.surface,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: STHeader(
                eyebrow: 'Admin',
                title: 'Bangle Purchases',
                actions: [
                  STHeaderAction(
                    icon: Icons.sync_rounded,
                    tooltip: syncing ? 'Syncing' : 'Sync now',
                    onPressed: syncing ? () {} : () => syncAndReload(_load),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                STTokens.space16,
                STTokens.space16,
                STTokens.space16,
                STTokens.space32 * 3,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Row(
                    children: [
                      Expanded(
                        child: STSearchField(
                          controller: _searchController,
                          hint: 'Search firm or bangle...',
                          onChanged: (value) => setState(() {
                            _search = value.trim().toLowerCase();
                            _applySearch();
                          }),
                        ),
                      ),
                      const SizedBox(width: STTokens.space8),
                      SizedBox.square(
                        dimension: 48,
                        child: IconButton.filled(
                          tooltip: 'Add purchase',
                          onPressed: _addPurchase,
                          icon: const Icon(Icons.add),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: STTokens.space16),
                  if (_loading)
                    const STLoading()
                  else if (_filtered.isEmpty)
                    const STEmptyState(
                      icon: Icons.shopping_bag_outlined,
                      title: 'No purchases',
                      subtitle: 'Add your first bangle purchase to track it.',
                    )
                  else
                    ..._supplierCards(),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _supplierCards() sync* {
    final matching =
        _filtered.map(SupplierPurchaseRepository.supplierKey).toSet();
    final groups = <String, List<Map<String, Object?>>>{};
    for (final purchase in _purchases) {
      final key = SupplierPurchaseRepository.supplierKey(purchase);
      if (matching.contains(key)) (groups[key] ??= []).add(purchase);
    }
    for (final entry in groups.entries) {
      final purchases = entry.value;
      final due = purchases.fold<num>(
          0, (total, row) => total + (row['due_amount'] as num));
      yield STCard(
        key: ValueKey(entry.key),
        padding: const EdgeInsets.all(STTokens.space8),
        child: Column(children: [
          ExpansionTile(
            expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                ? AnimationStyle.noAnimation
                : const AnimationStyle(
                    duration: Duration(milliseconds: 200),
                    curve: Curves.easeInOut),
            title: Text(
              purchases.first['firm_name'] as String,
              style: const TextStyle(
                  color: STTokens.primary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
                '${purchases.length} purchase${purchases.length == 1 ? '' : 's'}',
                style: const TextStyle(color: STTokens.inkSoft, fontSize: 13)),
            children: purchases.map(_purchaseCard).toList(),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: STTokens.space12,
              vertical: STTokens.space8,
            ),
            decoration: BoxDecoration(
              color: due > 0 ? STTokens.dangerTint : STTokens.successTint,
              borderRadius: BorderRadius.circular(STTokens.radiusMd),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: STTokens.space8,
              runSpacing: STTokens.space4,
              children: [
                const Text('Total due',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                Text(_money(due),
                    style: TextStyle(
                      color: due > 0 ? STTokens.danger : STTokens.success,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      fontFeatures: STTokens.numberFeatures,
                    )),
              ],
            ),
          ),
        ]),
      );
      yield const SizedBox(height: STTokens.space12);
    }
  }

  Widget _purchaseCard(Map<String, Object?> purchase) {
    final due = (purchase['due_amount'] as num).toDouble();
    final deliveredAt = purchase['delivered_at'] as int?;
    return Padding(
      padding: const EdgeInsets.only(bottom: STTokens.space12),
      child: STCard(
        padding: const EdgeInsets.all(STTokens.space12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _date(purchase['created_at'] as int?),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: STTokens.mediumWeight,
                    ),
                  ),
                ),
                const SizedBox(width: STTokens.space8),
                due <= 0
                    ? const STBadge(label: 'Paid', tone: STBadgeTone.success)
                    : Text(
                        _money(due),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: STTokens.danger,
                          fontSize: 17,
                          fontWeight: STTokens.boldWeight,
                          fontFeatures: STTokens.numberFeatures,
                        ),
                      ),
              ],
            ),
            const SizedBox(height: STTokens.space4),
            Text(
              '${purchase['bangle_description']} · Qty ${purchase['quantity']}',
              style: const TextStyle(color: STTokens.inkSoft),
            ),
            if ((purchase['location'] as String?)?.isNotEmpty == true ||
                (purchase['phone'] as String?)?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: STTokens.space4),
                child: Text(
                  [
                    if ((purchase['location'] as String?)?.isNotEmpty == true)
                      purchase['location'],
                    if ((purchase['phone'] as String?)?.isNotEmpty == true)
                      purchase['phone'],
                  ].join(' · '),
                  style: const TextStyle(
                      fontSize: STTokens.stockSubtitleSize,
                      color: STTokens.inkSoft),
                ),
              ),
            const SizedBox(height: STTokens.space8),
            Text(
              'Total ${_money(purchase['total_amount'])}  ·  Paid ${_money(purchase['paid_amount'])}',
              style: const TextStyle(
                  fontSize: STTokens.stockSubtitleSize,
                  color: STTokens.inkSoft),
            ),
            Text(
              deliveredAt == null
                  ? 'Delivery: Not delivered yet'
                  : 'Delivered: ${_date(deliveredAt)}',
              style: TextStyle(
                fontSize: STTokens.stockSubtitleSize,
                color: deliveredAt == null ? STTokens.danger : STTokens.inkSoft,
              ),
            ),
            const SizedBox(height: STTokens.space8),
            Row(
              children: [
                if (due > 0)
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _recordPayment(purchase),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40)),
                      child: const Text('Add payment'),
                    ),
                  )
                else
                  const Spacer(),
                const SizedBox(width: STTokens.space8),
                PopupMenuButton<_PurchaseAction>(
                  tooltip: 'Purchase actions',
                  onSelected: (action) {
                    switch (action) {
                      case _PurchaseAction.delivery:
                        _setDeliveryDate(purchase);
                      case _PurchaseAction.history:
                        _showPaymentHistory(purchase);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: _PurchaseAction.delivery,
                      child: Text(deliveredAt == null
                          ? 'Set delivery date'
                          : 'Change delivery date'),
                    ),
                    const PopupMenuItem(
                      value: _PurchaseAction.history,
                      child: Text('Payment history'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _PurchaseAction { delivery, history }

class _SupplierPurchaseFormSheet extends StatefulWidget {
  const _SupplierPurchaseFormSheet({required this.suppliers});

  final Map<String, Map<String, Object?>> suppliers;

  @override
  State<_SupplierPurchaseFormSheet> createState() =>
      _SupplierPurchaseFormSheetState();
}

class _SupplierPurchaseFormSheetState
    extends State<_SupplierPurchaseFormSheet> {
  final _firm = TextEditingController();
  final _location = TextEditingController();
  final _phone = TextEditingController();
  final _description = TextEditingController();
  final _quantity = TextEditingController();
  final _total = TextEditingController();
  final _paid = TextEditingController(text: '0');
  int? _deliveredAt;
  String _mode = 'cash';
  String? _error;
  String? _selectedSupplier;

  @override
  void dispose() {
    _firm.dispose();
    _location.dispose();
    _phone.dispose();
    _description.dispose();
    _quantity.dispose();
    _total.dispose();
    _paid.dispose();
    super.dispose();
  }

  Future<void> _pickDeliveryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deliveredAt == null
          ? now
          : DateTime.fromMillisecondsSinceEpoch(_deliveredAt!),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 20),
    );
    if (picked != null && mounted) {
      setState(() => _deliveredAt =
          DateTime(picked.year, picked.month, picked.day)
              .millisecondsSinceEpoch);
    }
  }

  void _save() {
    final quantity = int.tryParse(_quantity.text.trim());
    final total = _parseMoney(_total.text);
    final paid = _paid.text.trim().isEmpty ? 0.0 : _parseMoney(_paid.text);
    final phone = _phone.text.trim();
    final phoneError = validateOptionalPhone(phone);
    if (_firm.text.trim().isEmpty || _description.text.trim().isEmpty) {
      setState(() => _error = 'Firm name and bangle description are required.');
    } else if (quantity == null || quantity < 1) {
      setState(() => _error = 'Enter a quantity greater than zero.');
    } else if (total == null || total <= 0) {
      setState(() => _error = 'Enter a valid purchase total.');
    } else if (paid == null || paid < 0 || paid > total) {
      setState(() => _error = 'Paid amount must be between ₹0 and the total.');
    } else if (phoneError != null) {
      setState(() => _error = phoneError);
    } else {
      Navigator.pop(context, {
        'supplier_key': _selectedSupplier,
        'firm_name': _firm.text.trim(),
        'location': _location.text.trim(),
        'phone': phone,
        'bangle_description': _description.text.trim(),
        'quantity': quantity,
        'total_amount': total,
        'initially_paid': paid,
        'payment_mode': _mode,
        'delivered_at': _deliveredAt,
      });
    }
  }

  @override
  Widget build(BuildContext context) => _PurchaseFormFrame(
        title: 'Add bangle purchase',
        onSave: _save,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) _FormError(_error!),
            if (widget.suppliers.isNotEmpty) ...[
              const Text('Choose supplier',
                  style: TextStyle(
                      color: STTokens.inkSoft, fontWeight: FontWeight.w600)),
              const SizedBox(height: STTokens.space8),
              DropdownButtonFormField<String>(
                initialValue: '',
                isExpanded: true,
                decoration: const InputDecoration(),
                items: [
                  const DropdownMenuItem(
                      value: '', child: Text('Add new supplier')),
                  for (final supplier in widget.suppliers.entries)
                    DropdownMenuItem(
                        value: supplier.key,
                        child: Text(
                          [
                            supplier.value['firm_name'],
                            supplier.value['location'],
                            supplier.value['phone']
                          ]
                              .whereType<String>()
                              .where((value) => value.isNotEmpty)
                              .join(' · '),
                          overflow: TextOverflow.ellipsis,
                        )),
                ],
                onChanged: (key) {
                  final saved = widget.suppliers[key];
                  _selectedSupplier = saved == null ? null : key;
                  _firm.text = saved?['firm_name'] as String? ?? '';
                  _location.text = saved?['location'] as String? ?? '';
                  _phone.text = saved?['phone'] as String? ?? '';
                  setState(() => _error = null);
                },
              ),
              const SizedBox(height: STTokens.space12),
            ],
            _PurchaseTextField(controller: _firm, label: 'Firm name *'),
            _PurchaseTextField(controller: _location, label: 'Location'),
            _PurchaseTextField(
              controller: _phone,
              label: 'Mobile number',
              keyboardType: TextInputType.number,
              inputFormatters: phoneNumberFormatters,
            ),
            _PurchaseTextField(
              controller: _description,
              label: 'Bangle description / code *',
              maxLines: 2,
            ),
            _PurchaseTextField(
              controller: _quantity,
              label: 'Quantity *',
              keyboardType: TextInputType.number,
            ),
            _PurchaseTextField(
              controller: _total,
              label: 'Purchase total (₹) *',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            _PurchaseTextField(
              controller: _paid,
              label: 'Paid now (₹)',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            DropdownButtonFormField<String>(
              initialValue: _mode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment mode'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'online', child: Text('Online')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _mode = value);
              },
            ),
            const SizedBox(height: STTokens.space12),
            OutlinedButton.icon(
              onPressed: _pickDeliveryDate,
              icon: const Icon(Icons.event),
              label: Text(_deliveredAt == null
                  ? 'Delivery date (optional)'
                  : 'Delivered ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(_deliveredAt!))}'),
            ),
          ],
        ),
      );
}

class _SupplierPaymentSheet extends StatefulWidget {
  const _SupplierPaymentSheet({required this.due});

  final double due;

  @override
  State<_SupplierPaymentSheet> createState() => _SupplierPaymentSheetState();
}

class _SupplierPaymentSheetState extends State<_SupplierPaymentSheet> {
  final _amount = TextEditingController();
  String _mode = 'cash';
  int _paidOn = DateTime.now().millisecondsSinceEpoch;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.fromMillisecondsSinceEpoch(_paidOn),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 20),
    );
    if (picked != null && mounted) {
      setState(() => _paidOn = DateTime(picked.year, picked.month, picked.day)
          .millisecondsSinceEpoch);
    }
  }

  void _save() {
    final amount = _parseMoney(_amount.text);
    if (amount == null || amount <= 0 || amount > widget.due) {
      setState(() => _error =
          'Enter a valid amount up to ${formatIndianMoney(widget.due)}.');
      return;
    }
    Navigator.pop(context, {
      'amount': amount,
      'mode': _mode,
      'paid_on': _paidOn,
    });
  }

  @override
  Widget build(BuildContext context) => _PurchaseFormFrame(
        title: 'Add supplier payment',
        saveLabel: 'Record payment',
        onSave: _save,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Due: ${formatIndianMoney(widget.due)}',
                style: const TextStyle(color: STTokens.danger)),
            if (_error != null) _FormError(_error!),
            _PurchaseTextField(
              controller: _amount,
              label: 'Amount (₹)',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            DropdownButtonFormField<String>(
              initialValue: _mode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment mode'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'online', child: Text('Online')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _mode = value);
              },
            ),
            const SizedBox(height: STTokens.space12),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.event),
              label: Text(
                'Paid ${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(_paidOn))}',
              ),
            ),
          ],
        ),
      );
}

class _PurchaseHistorySheet extends StatelessWidget {
  const _PurchaseHistorySheet({
    required this.firmName,
    required this.payments,
  });

  final String firmName;
  final List<Map<String, Object?>> payments;

  @override
  Widget build(BuildContext context) => _PurchaseFormFrame(
        title: 'Payments · $firmName',
        saveLabel: 'Close',
        onSave: () => Navigator.pop(context),
        child: payments.isEmpty
            ? const STEmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'No payments yet',
                subtitle: 'Payments will appear here.')
            : Column(
                children: [
                  for (final payment in payments)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(formatIndianMoney(
                          (payment['amount'] as num).toDouble())),
                      subtitle: Text(
                        '${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(payment['paid_on'] as int))} · ${payment['mode'] == 'online' ? 'Online' : 'Cash'}${payment['note'] == null ? '' : ' · ${payment['note']}'}',
                      ),
                    ),
                ],
              ),
      );
}

class _PurchaseFormFrame extends StatelessWidget {
  const _PurchaseFormFrame({
    required this.title,
    required this.child,
    required this.onSave,
    this.saveLabel = 'Save purchase',
  });

  final String title;
  final Widget child;
  final VoidCallback onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width,
          height: (height * 0.85).clamp(280.0, 720.0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: STTokens.space8),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: child,
                  ),
                ),
                const SizedBox(height: STTokens.space8),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: STTokens.space8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: onSave,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, STTokens.filledButtonHeight),
                      ),
                      child: Text(saveLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PurchaseTextField extends StatelessWidget {
  const _PurchaseTextField({
    required this.controller,
    required this.label,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: STTokens.space12),
        child: TextField(
          controller: controller,
          keyboardType: keyboardType,
          onTap: keyboardType?.decimal == true
              ? () => clearZeroAmount(controller)
              : null,
          inputFormatters: inputFormatters,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label),
        ),
      );
}

class _FormError extends StatelessWidget {
  const _FormError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: STTokens.space12),
        child: Text(
          message,
          style: const TextStyle(
              color: STTokens.danger, fontSize: STTokens.stockSubtitleSize),
        ),
      );
}

double? _parseMoney(String text) {
  final value = text.trim();
  if (!RegExp(r'^(?:\d+(?:\.\d{1,2})?|\.\d{1,2})$').hasMatch(value)) {
    return null;
  }
  return double.tryParse(value);
}
