import 'package:material_ui/material_ui.dart';

import '../models/bangle.dart';
import '../theme/app_theme.dart';
import 'bangle_image.dart';
import 'color_dot.dart';
import 'stock_badge.dart';

class BangleCard extends StatelessWidget {
  const BangleCard({
    super.key,
    required this.bangle,
    required this.onTap,
    required this.onSell,
    required this.onPhotoTap,
    this.large = false,
  });

  final Bangle bangle;
  final VoidCallback onTap;
  final VoidCallback onSell;
  final VoidCallback onPhotoTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heroTag = 'bangle-image-${bangle.id ?? 'new'}';

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: large
            ? _largeLayout(context, scheme, heroTag)
            : _compactLayout(context, scheme, heroTag),
      ),
    );
  }

  Widget _compactLayout(
    BuildContext context,
    ColorScheme scheme,
    Object heroTag,
  ) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          BangleImage(
            path: bangle.imagePath,
            remotePath: bangle.imageRemotePath,
            bangleId: bangle.id,
            heroTag: heroTag,
            width: 76,
            height: 76,
            borderRadius: BorderRadius.circular(14),
            semanticLabel: '${bangle.color} bangle photo',
            onTap: onPhotoTap,
            onLongPress: onPhotoTap,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ColorDot(color: bangle.color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        bangle.color,
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${bangle.size} · ${bangle.unit}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (bangle.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    bangle.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${bangle.quantity} ${bangle.unit}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: bangle.quantity <= 0
                                ? AppColors.outOfStock
                                : scheme.onSurface,
                          ),
                    ),
                    StockBadge(quantity: bangle.quantity),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: bangle.quantity > 0 ? onSell : null,
            style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
            child: const Text('Sell'),
          ),
        ],
      ),
    );
  }

  Widget _largeLayout(
    BuildContext context,
    ColorScheme scheme,
    Object heroTag,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BangleImage(
          path: bangle.imagePath,
          remotePath: bangle.imageRemotePath,
          bangleId: bangle.id,
          thumbnail: true,
          heroTag: heroTag,
          width: double.infinity,
          height: 148,
          semanticLabel: '${bangle.color} bangle photo',
          onTap: onPhotoTap,
          onLongPress: onPhotoTap,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ColorDot(color: bangle.color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      bangle.color,
                      style: Theme.of(context).textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${bangle.size} · ${bangle.unit}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    '${bangle.quantity} ${bangle.unit}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  StockBadge(quantity: bangle.quantity),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: bangle.quantity > 0 ? onSell : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('Sell'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
