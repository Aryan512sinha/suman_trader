import 'package:material_ui/material_ui.dart';

import '../constants.dart';

class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, this.size = 12});

  final String color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final swatch = swatchFor(color);
    final needsBorder = color == 'White' || color == 'Silver';
    return Semantics(
      label: '$color swatch',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: swatch,
          shape: BoxShape.circle,
          border: needsBorder
              ? Border.all(color: scheme.outline, width: 1)
              : null,
        ),
      ),
    );
  }
}
