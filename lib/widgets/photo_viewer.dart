import '../design/st_tokens.dart';
import '../design/st_widgets.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';

class PhotoViewer extends StatelessWidget {
  const PhotoViewer({
    super.key,
    required this.path,
    required this.heroTag,
    required this.semanticLabel,
  });

  final String path;
  final Object heroTag;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    return Scaffold(
      backgroundColor: STTokens.photoBackdrop,
      appBar: const STHeader(eyebrow: 'Stock', showBack: true, title: 'Photo'),
      body: file.existsSync()
          ? PhotoView(
              imageProvider: FileImage(file),
              heroAttributes: PhotoViewHeroAttributes(tag: heroTag),
              backgroundDecoration:
                  const BoxDecoration(color: STTokens.photoBackdrop),
              semanticLabel: semanticLabel,
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3,
            )
          : Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.broken_image_outlined,
                    size: 64,
                    color: STTokens.surface.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Photo unavailable',
                    style: TextStyle(color: STTokens.surface),
                  ),
                ],
              ),
            ),
    );
  }
}
