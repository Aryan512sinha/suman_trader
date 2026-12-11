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

  static final Map<String, bool> _inFlight = {};

  @override
  State<BangleImage> createState() => _BangleImageState();
}

class _BangleImageState extends State<BangleImage> {
  String? _localPath;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _localPath = widget.path;
    _maybeDownload();
  }

  @override
  void didUpdateWidget(covariant BangleImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.remotePath != widget.remotePath) {
      _localPath = widget.path;
      _maybeDownload();
    }
  }

  Future<void> _maybeDownload() async {
    final remote = widget.remotePath;
    if (remote == null || remote.isEmpty) return;
    final local = _localPath ?? '';
    if (local.isNotEmpty && File(local).existsSync()) return;
    final key = remote;
    if (BangleImage._inFlight[key] == true) return;
    BangleImage._inFlight[key] = true;
    if (mounted) setState(() => _loading = true);
    try {
      final downloaded = await SyncService.instance.downloadPhoto(remote);
      if (downloaded != null) {
        if (widget.bangleId != null) {
          final db = await DbHelper.instance.db;
          await db.update('bangles', {'imagePath': downloaded}, where: 'id = ?', whereArgs: [widget.bangleId]);
        }
        if (mounted) {
          setState(() => _localPath = downloaded);
          debugPrint('[photo] downloaded $remote');
        }
      }
    } catch (e) {
      debugPrint('[photo] download FAILED ${widget.bangleId ?? ''}: $e');
    } finally {
      BangleImage._inFlight.remove(key);
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectivePath = _localPath ?? widget.path;
    final file = File(effectivePath);
    Widget image = SizedBox(
      width: widget.width,
      height: widget.height,
      child: file.existsSync()
          ? Image.file(file, width: widget.width, height: widget.height, fit: widget.fit)
          : (_loading ? const CircularProgressIndicator() : _placeholder(scheme)),
    );
    if (widget.borderRadius != BorderRadius.zero) {
      image = ClipRRect(borderRadius: widget.borderRadius, child: image);
    }
    Widget child = Semantics(label: widget.semanticLabel, container: true, child: image);
    if (widget.onTap != null || widget.onLongPress != null) {
      child = GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, onLongPress: widget.onLongPress, child: child);
    }
    if (widget.heroTag != null) child = Hero(tag: widget.heroTag!, child: child);
    return child;
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        color: scheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(Icons.photo_library_outlined, color: scheme.onSurfaceVariant, size: 32),
      );
}