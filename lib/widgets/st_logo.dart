import '../design/st_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Winged "ST" emblem extracted from the Suman Traders design PDF
/// (assets/branding/logo.png, transparent background). Rendered at the
/// requested [size] width; the emblem's native aspect ratio is preserved.
///
/// [color] is kept for call-site compatibility; the artwork is already gold.
class StLogo extends StatelessWidget {
  const StLogo({super.key, this.size = 120, this.color = STTokens.accent});

  final double size;
  final Color color;

  // Native artwork is 635x360 (width x height).
  static const double _aspect = 360 / 635;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/branding/logo.png',
      width: size,
      height: size * _aspect,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      isAntiAlias: true,
    );
  }
}
