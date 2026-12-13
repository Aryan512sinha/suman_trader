import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/db_helper.dart';

/// Finds or downloads the photo of one stock row.
/// Returns a real local file path, or null if the photo is not available yet.
class PhotoCache {
  PhotoCache._();
  static final PhotoCache instance = PhotoCache._();

  final Map<int, Future<String?>> _pending = {};
  final Map<int, DateTime> _failedAt = {};

  /// Call at the start of every sync so failed photos are tried again.
  void clearFailures() => _failedAt.clear();

  Future<String?> resolve(int localId) async {
    try {
      final db = await DbHelper.instance.db;
      final rows = await db.query(
        'bangles',
        columns: ['imagePath', 'image_remote_path'],
        where: 'id = ?',
        whereArgs: [localId],
        limit: 1,
      );
      if (rows.isEmpty) return null;

      // 1. A photo file that really exists on THIS phone.
      final local = rows.first['imagePath'] as String?;
      if (local != null && local.isNotEmpty && File(local).existsSync()) {
        return local;
      }

      // 2. Otherwise download it from the cloud.
      final remotePath = rows.first['image_remote_path'] as String?;
      if (remotePath == null || remotePath.isEmpty) return null;
      if (Supabase.instance.client.auth.currentSession == null) return null;

      final failed = _failedAt[localId];
      if (failed != null &&
          DateTime.now().difference(failed) < const Duration(seconds: 60)) {
        return null;
      }

      // Keep the in-flight future shared with callers.
      // ignore: unawaited_return_in_try_block
      return _pending.putIfAbsent(
        localId,
        () => _download(localId, remotePath)
            .whenComplete(() => _pending.remove(localId)),
      );
    } catch (e) {
      debugPrint('[photo] resolve error $localId: $e');
      return null;
    }
  }

  Future<String?> _download(int localId, String remotePath) async {
    try {
      final bytes = await Supabase.instance.client.storage
          .from('bangle-images')
          .download(remotePath);
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/photos');
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File('${folder.path}/$remotePath');
      await file.writeAsBytes(bytes, flush: true);

      // Save the local path only. Do NOT touch is_dirty or updated_at,
      // so this does not count as an edit and is not pushed again.
      final db = await DbHelper.instance.db;
      await db.update('bangles', {'imagePath': file.path},
          where: 'id = ?', whereArgs: [localId]);

      _failedAt.remove(localId);
      debugPrint('[photo] downloaded $localId');
      return file.path;
    } catch (e) {
      _failedAt[localId] = DateTime.now();
      debugPrint('[photo] download FAILED $localId: $e');
      return null;
    }
  }
}
