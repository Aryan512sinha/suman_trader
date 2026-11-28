import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../utils/image_store.dart';

/// One place for the file check, fallback and Hero tag so list, sheet and form
/// all show bangle photos the same way.
class BangleImage extends StatelessWidget {
  const BangleImage({
    super.key,
    required this.path,
    this.heroTag,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
    this.semanticLabel = 'Bangle photo',
    this.onTap,
    this.onLongPress,
    this.thumbnail = false,
  });

  final String path;
  final Object? heroTag;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius borderRadius;
  final String semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Lists decode the small thumbnail at display size; zoom/edit use the full photo.
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectivePath = thumbnail ? thumbnailPathFor(path) : path;
    var file = File(effectivePath);
    if (thumbnail && !file.existsSync()) file = File(path); // old item

    final cacheWidth = thumbnail && width != null && width!.isFinite
        ? (width! * MediaQuery.devicePixelRatioOf(context) * 2).round()
        : null;
    Widget image = SizedBox(
      width: width,
      height: height,
      child: file.existsSync()
          ? Image.file(
              file,
              width: width,
              height: height,
              fit: fit,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              errorBuilder: (context, error, stackTrace) => _placeholder(scheme),
            )
          : _placeholder(scheme),
    );
    if (borderRadius != BorderRadius.zero) {
      image = ClipRRect(borderRadius: borderRadius, child: image);
    }

    Widget child = Semantics(
      label: semanticLabel,
      container: true,
      child: image,
    );
    if (onTap != null || onLongPress != null) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: child,
      );
    }
    if (heroTag != null) {
      child = Hero(tag: heroTag!, child: child);
    }
    return child;
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        color: scheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(
          Icons.photo_library_outlined,
          color: scheme.onSurfaceVariant,
          size: 32,
        ),
      );
}
