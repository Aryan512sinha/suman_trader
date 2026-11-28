import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

class ShimmerCard extends StatelessWidget {
  const ShimmerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final block = scheme.surfaceContainerHighest;
    return Shimmer.fromColors(
      baseColor: block,
      highlightColor: block.withValues(alpha: 0.45),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: block,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(width: 120, height: 14, color: block),
                    const SizedBox(height: 10),
                    Container(width: 76, height: 12, color: block),
                    const SizedBox(height: 10),
                    Container(width: 96, height: 12, color: block),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
