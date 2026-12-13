import '../design/st_tokens.dart';
import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../theme/app_colors.dart';

class StockBadge extends StatelessWidget {
  const StockBadge({super.key, required this.quantity});

  final int quantity;

  @override
  Widget build(BuildContext context) {
    final out = quantity <= 0;
    final low = !out && quantity <= kLowStockThreshold;
    final label = out
        ? 'Out of stock'
        : low
            ? 'Low (<=$kLowStockThreshold)'
            : 'In stock';
    final background = out
        ? AppColors.outOfStock
        : low
            ? AppColors.lowStock
            : AppColors.inStock;
    final foreground = low ? AppColors.ink : STTokens.surface;

    return Semantics(
      label: 'Stock status: $label',
      child: Container(
        constraints: const BoxConstraints(minHeight: 26),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }
}
