import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../db/db_helper.dart';
import '../utils/image_store.dart';
import '../sync/sync_service.dart';

class BangleImage extends StatefulWidget {
  const BangleImage({
    super.key,
    required this.path,
    this.remotePath,
    this.bangleId,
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
  final String? remotePath;
  final int? bangleId;
  final Object? heroTag;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius borderRadius;
  final String semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool thumbnail;

  @override
  State<BangleImage> createState() => _BangleImageState();
}

class _BangleImageState extends State<BangleImage> {
  late Future<String?> _displayPath;

  @override
  void initState() {
    super.initState();
    _displayPath = _resolve();
  }

  @override
  void didUpdateWidget(covariant BangleImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.remotePath != widget.remotePath ||
        oldWidget.thumbnail != widget.thumbnail ||
        oldWidget.bangleId != widget.bangleId) {
      _displayPath = _resolve();
    }
  }

  Future<String?> _resolve() async {
    var path = widget.path;
    final remote = widget.remotePath;
    final id = widget.bangleId;
    final thumbnail = widget.thumbnail;
    if (path.isEmpty || !await File(path).exists()) {
      if (remote == null || remote.isEmpty) return null;
      final downloaded = await SyncService.instance.downloadPhoto(remote);
      if (downloaded == null) return null;
      path = downloaded;
      if (id != null) {
        final db = await DbHelper.instance.db;
        await db.update('bangles', {'imagePath': path},
            where: 'id = ? AND image_remote_path = ?', whereArgs: [id, remote]);
      }
    }
    if (thumbnail) {
      final small = thumbnailPathFor(path);
      if (await File(small).exists()) return small;
    }
    return path;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget image = SizedBox(
      width: widget.width,
      height: widget.height,
      child: FutureBuilder<String?>(
        future: _displayPath,
        builder: (context, snapshot) {
          final path = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done || path == null) {
            return _placeholder(scheme);
          }
          return Image.file(File(path),
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              cacheWidth: widget.thumbnail
                  ? ((widget.width ?? 72) *
                          MediaQuery.devicePixelRatioOf(context))
                      .ceil()
                  : null,
              errorBuilder: (_, __, ___) => _placeholder(scheme));
        },
      ),
    );
    if (widget.borderRadius != BorderRadius.zero) {
      image = ClipRRect(borderRadius: widget.borderRadius, child: image);
    }
    Widget child =
        Semantics(label: widget.semanticLabel, container: true, child: image);
    if (widget.onTap != null || widget.onLongPress != null) {
      child = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: child);
    }
    if (widget.heroTag != null) {
      child = Hero(tag: widget.heroTag!, child: child);
    }
    return child;
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        color: scheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(Icons.photo_library_outlined,
            color: scheme.onSurfaceVariant, size: 32),
      );
}
