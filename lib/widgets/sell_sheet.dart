import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../db/db_helper.dart';
import '../models/bangle.dart';
import 'bangle_image.dart';
import 'color_dot.dart';

/// Parsed sell amount, or null when the field is empty / not a number.
int? parseSellQuantity(String text) => int.tryParse(text.trim());

/// Inline validation shared by the sheet and the tests.
String? validateSellQuantity(String text, int available) {
  final qty = parseSellQuantity(text);
  if (qty == null || qty <= 0) return 'Enter at least 1';
  if (qty > available) return 'Only $available available';
  return null;
}

/// The one place a sale is checked and written. Returns the sold quantity, or
/// null when the sale was invalid (nothing is written in that case).
Future<int?> commitSale({
  required int id,
  required int available,
  required String input,
}) async {
  if (validateSellQuantity(input, available) != null) return null;
  final qty = parseSellQuantity(input)!;
  final remoteId = await DbHelper.instance.getRemoteId(id);
  if (remoteId != null) {
    await DbHelper.instance.sell(id, remoteId, -qty);
  } else {
    await DbHelper.instance.setQuantity(id, available - qty);
  }
  return qty;
}

Future<int?> showSellSheet(BuildContext context, Bangle bangle) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SellSheet(bangle: bangle),
  );
}

class SellSheet extends StatefulWidget {
  const SellSheet({super.key, required this.bangle});

  final Bangle bangle;

  @override
  State<SellSheet> createState() => _SellSheetState();
}

class _SellSheetState extends State<SellSheet> {
  late final TextEditingController _qty;

  int get _available => widget.bangle.quantity;

  @override
  void initState() {
    super.initState();
    _qty = TextEditingController(text: '1');
    _qty.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _setQty(int value) {
    _qty.text = value.clamp(1, _available).toString();
  }

  Widget _quickChip(BuildContext context, String label, int amount) {
    final enabled = amount <= _available;
    return ChoiceChip(
      label: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Text(label),
      ),
      selected: parseSellQuantity(_qty.text) == amount,
      showCheckmark: false,
      onSelected: enabled ? (_) => _setQty(amount) : null,
      labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: enabled
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = validateSellQuantity(_qty.text, _available);
    final qty = parseSellQuantity(_qty.text);
    final remaining = error == null ? _available - qty! : null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.86,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Sell ${widget.bangle.unit}s', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      BangleImage(
                        path: widget.bangle.imagePath,
                        remotePath: widget.bangle.imageRemotePath,
                        bangleId: widget.bangle.id,
                        height: 64,
                        borderRadius: BorderRadius.circular(12),
                        semanticLabel: '${widget.bangle.color} bangle photo',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ColorDot(color: widget.bangle.color),
                                const SizedBox(width: 8),
                                Text(
                                  widget.bangle.color,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${widget.bangle.size} · $_available ${widget.bangle.unit} available',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('How many?', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Decrease quantity',
                        onPressed: (qty ?? 1) > 1 ? () => _setQty((qty ?? 1) - 1) : null,
                        icon: const Icon(Icons.remove),
                      ),
                      SizedBox(
                        width: 92,
                        child: TextField(
                          controller: _qty,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: const InputDecoration(hintText: 'Qty'),
                          onSubmitted: (_) {
                            if (error == null) Navigator.pop(context, qty);
                          },
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Increase quantity',
                        onPressed: qty != null && qty < _available
                            ? () => _setQty(qty + 1)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      _quickChip(context, '1', 1),
                      _quickChip(context, '5', 5),
                      _quickChip(context, '10', 10),
                      ChoiceChip(
                        label: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                          child: Text('All'),
                        ),
                        selected: qty == _available,
                        showCheckmark: false,
                        onSelected: (_) => _setQty(_available),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error ?? 'Remaining after sale: $remaining ${widget.bangle.unit}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: error == null ? scheme.onSurfaceVariant : scheme.error,
                        fontWeight: error == null ? FontWeight.w500 : FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: error == null ? () => Navigator.pop(context, qty) : null,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    child: Text(qty == null ? 'Confirm sale' : 'Sell $qty ${widget.bangle.unit}'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
