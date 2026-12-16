import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/st_tokens.dart';
import '../design/st_widgets.dart';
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

Future<StockSale?> showSellSheet(BuildContext context, Bangle bangle) {
  return showModalBottomSheet<StockSale>(
    context: context,
    sheetAnimationStyle: STTokens.sheetMotion(context),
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

class StockSale {
  const StockSale({required this.sets, required this.boxes});

  final int sets;
  final int boxes;
}

String? validateStockSale({
  required String setsInput,
  required String boxesInput,
  required int availableSets,
  required int availableBoxes,
}) {
  final sets = int.tryParse(setsInput.trim());
  final boxes = int.tryParse(boxesInput.trim());
  if (sets == null || boxes == null || sets < 0 || boxes < 0) {
    return 'Enter valid set and box quantities';
  }
  if (sets + boxes < 1) return 'Enter at least 1 set or box';
  if (sets > availableSets || boxes > availableBoxes) {
    return 'Available: $availableSets sets and $availableBoxes boxes';
  }
  return null;
}

Future<StockSale?> commitStockSale({
  required int id,
  required int availableSets,
  required int availableBoxes,
  required String setsInput,
  required String boxesInput,
}) async {
  if (validateStockSale(
        setsInput: setsInput,
        boxesInput: boxesInput,
        availableSets: availableSets,
        availableBoxes: availableBoxes,
      ) !=
      null) {
    return null;
  }
  final sale = StockSale(
    sets: int.parse(setsInput.trim()),
    boxes: int.parse(boxesInput.trim()),
  );
  await DbHelper.instance.sellStock(
    id: id,
    sets: sale.sets,
    boxes: sale.boxes,
  );
  return sale;
}

class _SellSheetState extends State<SellSheet> {
  late final TextEditingController _sets;
  late final TextEditingController _boxes;

  @override
  void initState() {
    super.initState();
    _sets = TextEditingController(text: '0');
    _boxes = TextEditingController(text: '0');
    _sets.addListener(() => setState(() {}));
    _boxes.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _sets.dispose();
    _boxes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = validateStockSale(
      setsInput: _sets.text,
      boxesInput: _boxes.text,
      availableSets: widget.bangle.sets,
      availableBoxes: widget.bangle.boxes,
    );
    final sets = int.tryParse(_sets.text) ?? 0;
    final boxes = int.tryParse(_boxes.text) ?? 0;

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
                  Text('Sell stock', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      BangleImage(
                        path: widget.bangle.imagePath,
                        remotePath: widget.bangle.imageRemotePath,
                        bangleId: widget.bangle.id,
                        width: 64,
                        height: 64,
                        thumbnail: true,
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
                              '${widget.bangle.size} · ${widget.bangle.sets} sets · ${widget.bangle.boxes} boxes available',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const STSectionLabel('Quantity to sell'),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _sets,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: 'Sets (max ${widget.bangle.sets})',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _boxes,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: 'Boxes (max ${widget.bangle.boxes})',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error ??
                          'Remaining: ${widget.bangle.sets - sets} sets · ${widget.bangle.boxes - boxes} boxes',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: error == null
                            ? scheme.onSurfaceVariant
                            : scheme.error,
                        fontWeight:
                            error == null ? FontWeight.w500 : FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: error == null
                        ? () => Navigator.pop(
                              context,
                              StockSale(sets: sets, boxes: boxes),
                            )
                        : null,
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
                    child: const Text('Confirm sale'),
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
