import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Old items have no thumbnail, so callers fall back to the original file.
String thumbnailPathFor(String originalPath) => p.join(
      p.dirname(originalPath),
      '${p.basenameWithoutExtension(originalPath)}_thumb.jpg',
    );

/// Decodes and writes a ~300px JPEG off the UI thread.
Future<String> createThumbnail(String originalPath) async {
  final thumbPath = thumbnailPathFor(originalPath);
  await compute(_writeThumbnail, <String>[originalPath, thumbPath]);
  return thumbPath;
}

Future<void> _writeThumbnail(List<String> paths) async {
  final decoded = img.decodeImage(await File(paths.first).readAsBytes());
  if (decoded == null) return;
  final target = decoded.width > 300 ? 300 : decoded.width;
  final thumb = img.copyResize(decoded, width: target);
  await File(paths.last).writeAsBytes(img.encodeJpg(thumb, quality: 70));
}

Future<List<int>?> readIfExists(String path) async {
  final file = File(path);
  return await file.exists() ? file.readAsBytes() : null;
}

Future<void> deleteImageFiles(String path) async {
  for (final candidate in <String>[path, thumbnailPathFor(path)]) {
    final file = File(candidate);
    if (await file.exists()) await file.delete();
  }
}

/// Used by delete Undo: puts back the original and its thumbnail bytes.
Future<void> restoreImageFiles({
  required String path,
  required List<int>? original,
  required List<int>? thumbnail,
}) async {
  if (original != null) await File(path).writeAsBytes(original);
  if (thumbnail != null) {
    await File(thumbnailPathFor(path)).writeAsBytes(thumbnail);
  }
}
