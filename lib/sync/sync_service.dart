import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/db_helper.dart';

enum SyncErrorType { offline, failed, retry }

SyncErrorType classifyError(Object e) {
  final s = e.toString().toLowerCase();
  if (s.contains('socketexception') ||
      s.contains('host lookup') ||
      s.contains('timeout') ||
      s.contains('no connection') ||
      s.contains('authretryablefetchexception')) {
    return SyncErrorType.offline;
  }
  if (s.contains('401') ||
      s.contains('403') ||
      s.contains('42501') ||
      s.contains('missing column') ||
      s.contains('missing table')) {
    return SyncErrorType.failed;
  }
  if (s.contains('5')) return SyncErrorType.retry;
  return SyncErrorType.failed;
}

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  bool _running = false;

  Future<void> push() async {
    if (_running) return;
    _running = true;
    try {
      final client = Supabase.instance.client;
      final db = await DbHelper.instance.db;
      final rows = await db.query('bangles', where: 'is_dirty = 1');
      final chunks = <List<Map<String, dynamic>>>[];
      for (var i = 0; i < rows.length; i += 50) {
        chunks
            .add(rows.sublist(i, i + 50 > rows.length ? rows.length : i + 50));
      }
      for (final chunk in chunks) {
        final payload = chunk.map((r) async {
          final remoteId = r['remote_id'] as String;
          final imagePath = r['imagePath'] as String?;
          final imageRemotePath = r['image_remote_path'] as String?;
          final embeddingJson = r['image_embedding'] as String?;
          bool exists = false;
          try {
            final existing = await client
                .from('bangles')
                .select('id')
                .eq('id', remoteId)
                .maybeSingle();
            exists = existing != null;
          } catch (_) {}
          final map = <String, dynamic>{
            'id': remoteId,
            'type': r['type'],
            'color': r['color'],
            'size': r['size'],
            'unit': r['unit'],
            'description': r['description'],
            'image_path': imagePath == null || imagePath.isEmpty
                ? null
                : imageRemotePath ?? '$remoteId.jpg',
            'image_embedding':
                embeddingJson == null ? null : jsonDecode(embeddingJson),
            'added_by': client.auth.currentUser?.id,
            'updated_at': r['updated_at'] == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int)
                    .toUtc()
                    .toIso8601String(),
            'deleted_at': (r['is_deleted'] as int? ?? 0) == 1
                ? DateTime.now().toUtc().toIso8601String()
                : null,
          };
          if (!exists) {
            map['quantity'] = r['quantity'];
          }
          return map;
        }).toList();
        final resolved = await Future.wait(payload);
        await client.from('bangles').upsert(resolved, onConflict: 'id');
        for (final r in chunk) {
          final id = r['id'] as int;
          final imagePath = r['imagePath'] as String?;
          final imageRemotePath = r['image_remote_path'] as String?;
          if (imagePath != null &&
              imagePath.isNotEmpty &&
              (imageRemotePath == null || imageRemotePath.isEmpty)) {
            final file = File(imagePath);
            if (await file.exists()) {
              final remotePath = '${r['remote_id']}.jpg';
              await client.storage.from('bangle-images').upload(
                  remotePath, file,
                  fileOptions: const FileOptions(upsert: true));
              await db.update(
                'bangles',
                {'image_remote_path': remotePath},
                where: 'id = ?',
                whereArgs: [id],
              );
            }
          }
          final before = await db.query('bangles',
              columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
          final beforeUa = before.isEmpty ? null : before.first['updated_at'];
          final after = await db.query('bangles',
              columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
          final afterUa = after.isEmpty ? null : after.first['updated_at'];
          if (beforeUa == afterUa) {
            await db.update('bangles', {'is_dirty': 0},
                where: 'id = ?', whereArgs: [id]);
          }
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<void> pull() async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final syncRows = await db
        .query('sync_state', where: "table_name = ?", whereArgs: ['bangles']);
    int last =
        syncRows.isEmpty ? 0 : (syncRows.first['last_synced_at'] as int? ?? 0);
    final remote = await client
        .from('bangles')
        .select()
        .gt('updated_at',
            DateTime.fromMillisecondsSinceEpoch(last).toUtc().toIso8601String())
        .order('updated_at');
    for (final r in remote) {
      final remoteId = r['id'] as String;
      final existing = await db
          .query('bangles', where: 'remote_id = ?', whereArgs: [remoteId]);
      final isDeleted = r['deleted_at'] != null;
      final remoteImagePath =
          _storageImagePath(r['image_path'] as String?, remoteId);
      final embedding = _encodeEmbedding(r['image_embedding']);
      if (existing.isEmpty) {
        await db.insert('bangles', {
          'remote_id': remoteId,
          'type': r['type'],
          'color': r['color'],
          'size': r['size'],
          'unit': r['unit'],
          'description': r['description'],
          'imagePath': '',
          'image_remote_path': remoteImagePath,
          'image_embedding': embedding,
          'quantity': r['quantity'],
          'added_by': r['added_by'],
          'updated_at':
              DateTime.parse(r['updated_at'] as String).millisecondsSinceEpoch,
          'is_dirty': 0,
          'is_deleted': isDeleted ? 1 : 0,
          'createdAt':
              DateTime.parse(r['created_at'] as String).millisecondsSinceEpoch,
        });
      } else {
        final local = existing.first;
        if ((local['is_dirty'] as int? ?? 0) == 1) continue;
        await db.update(
            'bangles',
            {
              'type': r['type'],
              'color': r['color'],
              'size': r['size'],
              'unit': r['unit'],
              'description': r['description'],
              'imagePath': local['image_remote_path'] == remoteImagePath
                  ? local['imagePath']
                  : '',
              'image_remote_path': remoteImagePath,
              'image_embedding': embedding,
              'quantity': r['quantity'],
              'updated_at': DateTime.parse(r['updated_at'] as String)
                  .millisecondsSinceEpoch,
              'is_deleted': isDeleted ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [local['id']]);
      }
    }
    if (remote.isNotEmpty) {
      final maxUpdated = remote
          .map((r) =>
              DateTime.parse(r['updated_at'] as String).millisecondsSinceEpoch)
          .reduce((a, b) => a > b ? a : b);
      await db.insert(
          'sync_state', {'table_name': 'bangles', 'last_synced_at': maxUpdated},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> replayOutbox() async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final rows = await db.query('outbox', orderBy: 'created_at ASC');
    for (final r in rows) {
      final remoteId = r['remote_id'] as String;
      final delta = r['delta'] as int;
      try {
        await client
            .rpc('adjust_stock', params: {'p_id': remoteId, 'p_delta': delta});
        await db.delete('outbox', where: 'id = ?', whereArgs: [r['id']]);
      } catch (e) {
        await db.update(
            'outbox', {'attempts': (r['attempts'] as int? ?? 0) + 1},
            where: 'id = ?', whereArgs: [r['id']]);
        // If insufficient stock, fetch real quantity and fix local
        // (best-effort; message left to caller)
      }
    }
  }

  Future<void> firstSync(
      {void Function(int done, int total)? onProgress}) async {
    final db = await DbHelper.instance.db;
    final rows = await db.query('bangles');
    final total = rows.length;
    var done = 0;
    for (final r in rows) {
      await db.update('bangles', {'is_dirty': 1},
          where: 'id = ?', whereArgs: [r['id']]);
      done++;
      onProgress?.call(done, total);
    }
    await push();
    await db.insert(
        'sync_state',
        {
          'table_name': 'first_sync',
          'last_synced_at': DateTime.now().millisecondsSinceEpoch
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> fetchProfiles() async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final rows = await client.from('profiles').select('id, username');
    for (final r in rows) {
      await db.insert(
          'profiles_cache', {'id': r['id'], 'username': r['username']},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<String?> usernameFor(String? id) async {
    if (id == null) return null;
    final db = await DbHelper.instance.db;
    final rows =
        await db.query('profiles_cache', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return rows.first['username'] as String?;
  }

  Future<String?> downloadPhoto(String remotePath) async {
    final client = Supabase.instance.client;
    final bytes =
        await client.storage.from('bangle-images').download(remotePath);
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, p.basename(remotePath)));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  String? _storageImagePath(String? imagePath, String remoteId) {
    if (imagePath == null || imagePath.isEmpty) return null;
    if (p.basename(imagePath) != imagePath) return '$remoteId.jpg';
    return imagePath;
  }

  String? _encodeEmbedding(Object? embedding) {
    if (embedding == null) return null;
    if (embedding is String) return embedding;
    if (embedding is! List) {
      throw const FormatException('Remote bangle embedding must be an array');
    }
    return jsonEncode(embedding);
  }

  Future<void> sync() async {
    await replayOutbox();
    await push();
    await pull();
    await fetchProfiles();
  }
}
