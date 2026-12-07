import 'dart:io';

import 'package:flutter/widgets.dart';

import '../sync/photo_cache.dart';

/// Gives its builder the photo's local file path, downloading it if needed.
/// The builder gets null while there is no photo yet: show the placeholder.
class ResolvedPhotoPath extends StatefulWidget {
  const ResolvedPhotoPath({
    super.key,
    required this.localId,
    required this.builder,
    this.initialPath,
    this.remotePathKey,
  });

  final int localId;
  final String? initialPath;

  /// The row's image_remote_path, so the widget re-checks when it changes.
  final String? remotePathKey;

  final Widget Function(BuildContext context, String? path) builder;

  @override
  State<ResolvedPhotoPath> createState() => _ResolvedPhotoPathState();
}

class _ResolvedPhotoPathState extends State<ResolvedPhotoPath> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(ResolvedPhotoPath old) {
    super.didUpdateWidget(old);
    if (old.localId != widget.localId ||
        old.initialPath != widget.initialPath ||
        old.remotePathKey != widget.remotePathKey) {
      _check();
    }
  }

  void _check() {
    final p = widget.initialPath;
    if (p != null && p.isNotEmpty && File(p).existsSync()) {
      _path = p;
      return;
    }
    _path = null;
    final id = widget.localId;
    PhotoCache.instance.resolve(id).then((found) {
      if (!mounted || widget.localId != id) return;
      if (found != _path) setState(() => _path = found);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _path);
}