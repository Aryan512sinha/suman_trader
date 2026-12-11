import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/db_helper.dart';

enum SyncErrorType { offline, failed, retry }

SyncErrorType classifyError(Object e) {
  if (e is SocketException || e is TimeoutException) {
    return SyncErrorType.offline;
  }
  final s = e.toString().toLowerCase();
  if (s.contains('socketexception') ||
      s.contains('host lookup') ||
      s.contains('timeout') ||
      s.contains('no connection') ||
      s.contains('connection closed') ||
      s.contains('connection reset') ||
      s.contains('network is unreachable') ||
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
  // A standalone 5xx number (500, 503...). Does not match things like PGRST205.
  if (RegExp(r'\b5\d\d\b').hasMatch(s)) return SyncErrorType.retry;
  return SyncErrorType.failed;
}

enum SyncStatus { ok, offline, failed, notSignedIn, busy }

class SyncResult {
  SyncStatus status = SyncStatus.ok;
  bool offline = false;
  int sent = 0;
  int received = 0;
  int salesSent = 0;
  int pending = 0;
  final List<String> errors = [];
  final List<String> warnings = [];
  final List<String> notices = [];

  bool get isOk => status == SyncStatus.ok;

  String get message {
    final extra = notices.isEmpty ? '' : ' ${notices.join(' ')}';
    switch (status) {
      case SyncStatus.ok:
        final warn = warnings.isEmpty ? '' : ' ${warnings.join(' ')}';
        final wait = pending > 0 ? ' ($pending waiting)' : '';
        return 'Synced: $sent sent, $received received.$wait$warn$extra';
      case SyncStatus.offline:
        return 'No internet. Your changes are saved on this phone and will sync later.';
      case SyncStatus.notSignedIn:
        return 'This phone is not signed in to the cloud, so it cannot sync.';
      case SyncStatus.busy:
        return 'A sync is already running.';
      case SyncStatus.failed:
        final first = errors.isEmpty ? 'unknown error' : errors.first;
        return 'Sync failed: $first$extra';
    }
  }
}

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  bool _running = false;
  final Map<String, bool> _colCache = {};

  // ---------------------------------------------------------------------------
  // Main entry point: push, then sales, then pull. Never throws.
  // ---------------------------------------------------------------------------
  Future<SyncResult> sync() async {
    final result = SyncResult();
    if (_running) {
      result.status = SyncStatus.busy;
      return result;
    }
    if (Supabase.instance.client.auth.currentSession == null) {
      result.status = SyncStatus.notSignedIn;
      return result;
    }
    _running = true;
    debugPrint('[sync] start');
    try {
      await _step('push', result, () => _pushImpl(result));
      await _step('sales', result, () => _replayImpl(result));
      await _step('pull', result, () => _pullImpl(result));
      await _step('profiles', result, () => fetchProfiles());
      try {
        result.pending = await _pendingCount();
      } catch (_) {}
    } finally {
      _running = false;
    }
    if (result.errors.isEmpty) {
      result.status = SyncStatus.ok;
    } else if (result.offline) {
      result.status = SyncStatus.offline;
    } else {
      result.status = SyncStatus.failed;
    }
    debugPrint('[sync] finished: ${result.message}');
    return result;
  }

  Future<void> _step(
      String name, SyncResult r, Future<void> Function() body) async {
    try {
      await body();
    } catch (e, st) {
      debugPrint('[sync] $name error: $e');
      if (kDebugMode) debugPrintStack(stackTrace: st, maxFrames: 5);
      if (classifyError(e) == SyncErrorType.offline) r.offline = true;
      r.errors.add('$name: ${_describe(e)}');
    }
  }

  String _describe(Object e) {
    String s;
    if (e is PostgrestException) {
      s = '${e.code ?? ''} ${e.message}'.trim();
    } else if (e is StorageException) {
      s = e.message;
    } else {
      s = e.toString();
    }
    return s.length > 140 ? '${s.substring(0, 140)}…' : s;
  }

  // Direct calls (tests, first sync). They throw on errors.
  Future<void> push() => _pushImpl(SyncResult());
  Future<void> pull() => _pullImpl(SyncResult());
  Future<void> replayOutbox() => _replayImpl(SyncResult());

  // ---------------------------------------------------------------------------
  // PUSH
  // ---------------------------------------------------------------------------
  Future<void> _pushImpl(SyncResult r) async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final userId = client.auth.currentUser?.id;

    final rows = await db.query('bangles', where: 'is_dirty = 1');
    debugPrint('[sync] push ${rows.length} rows');
    for (var i = 0; i < rows.length; i += 50) {
      final chunk = rows
          .sublist(i, min(i + 50, rows.length))
          .map((e) {
        final row = Map<String, dynamic>.from(e);
        // Normalise older local rows that may have null sets/boxes/quantity
        row['sets'] = (row['sets'] as num?)?.toInt() ?? 0;
        row['boxes'] = (row['boxes'] as num?)?.toInt() ?? 0;
        row['quantity'] = (row['quantity'] as num?)?.toInt() ?? 0;
        return row;
      })
          .toList();

      // Every row needs a remote id.
      for (final row in chunk) {
        final rid = row['remote_id'] as String?;
        if (rid == null || rid.isEmpty) {
          final fresh = _uuidV4();
          await db.update('bangles', {'remote_id': fresh},
              where: 'id = ?', whereArgs: [row['id']]);
          row['remote_id'] = fresh;
        }
      }

      // ONE query tells us which rows already exist in the cloud.
      // If this fails the push stops. We never guess "does not exist".
      final ids = chunk.map((row) => row['remote_id'] as String).toList();
      final existingRows =
          await client.from('bangles').select('id').inFilter('id', ids);
      final existingIds = <String>{
        for (final e in existingRows) e['id'] as String
      };

      final payload = <Map<String, dynamic>>[];
      final sentRows = <Map<String, dynamic>>[];
      final photoFailed = <int>{};

      for (final row in chunk) {
        final remoteId = row['remote_id'] as String;
        final localId = row['id'] as int;
        final exists = existingIds.contains(remoteId);
        final isDeleted = (row['is_deleted'] as int? ?? 0) == 1;

        // A deleted row that never reached the cloud needs no upload.
        if (isDeleted && !exists) {
          await _markClean(db, row);
          continue;
        }

        // Photo first. A failed photo never stops the sync.
        var remotePhoto = row['image_remote_path'] as String?;
        final localPhoto = row['imagePath'] as String?;
        if ((remotePhoto == null || remotePhoto.isEmpty) &&
            localPhoto != null &&
            localPhoto.isNotEmpty) {
          final file = File(localPhoto);
          if (file.existsSync()) {
            try {
              final rp = '$remoteId.jpg';
              await client.storage.from('bangle-images').upload(rp, file,
                  fileOptions: const FileOptions(upsert: true));
              remotePhoto = rp;
              await db.update('bangles', {'image_remote_path': rp},
                  where: 'id = ?', whereArgs: [localId]);
              debugPrint('[sync] photo upload $remoteId OK');
            } catch (e) {
              photoFailed.add(localId);
              debugPrint('[sync] photo upload FAILED $remoteId: $e');
            }
          }
        }

        final map = <String, dynamic>{
          'id': remoteId,
          'type': row['type'],
          'color': row['color'],
          'size': row['size'],
          'unit': row['unit'],
          'description': row['description'],
          'updated_at': row['updated_at'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int)
                  .toUtc()
                  .toIso8601String(),
          'deleted_at':
              isDeleted ? DateTime.now().toUtc().toIso8601String() : null,
        };
        if (remotePhoto != null && remotePhoto.isNotEmpty) {
          map['image_remote_path'] = remotePhoto;
        }
        final emb = row['image_embedding'] as String?;
        if (emb != null && emb.isNotEmpty) {
          try {
            map['image_embedding'] = jsonDecode(emb);
          } catch (_) {}
        }

        // Stock counts and added_by are sent only for new rows. Later stock
        // changes go through the dimension-aware outbox.
        if (!exists) {
          final pending = await _pendingStockDelta(db, remoteId);
          final sets = max(
            0,
            ((row['sets'] as num?)?.toInt() ?? 0) - pending['sets']!,
          );
          final boxes = max(
            0,
            ((row['boxes'] as num?)?.toInt() ?? 0) - pending['boxes']!,
          );
          map['sets'] = sets;
          map['boxes'] = boxes;
          map['quantity'] = sets + boxes;
          final localAdder = row['added_by'] as String?;
          map['added_by'] = _isUuid(localAdder) ? localAdder : userId;
        }

        payload.add(map);
        sentRows.add(row);
      }

      if (payload.isNotEmpty) {
        try {
          await client.from('bangles').upsert(payload, onConflict: 'id');
          r.sent += payload.length;
        } catch (e) {
          debugPrint('[sync] upsert payload: $payload');
          rethrow;
        }
      }

      for (final row in sentRows) {
        if (photoFailed.contains(row['id'] as int)) {
          r.warnings.add('A photo could not be uploaded yet.');
          continue; // stays dirty, retried on the next sync
        }
        await _markClean(db, row);
      }
    }
    await pushBoxInventory(client, db);
  }

  Future<void> pushBoxInventory(SupabaseClient client, Database db) async {
    final groups = await db.rawQuery('''
      SELECT x.*, b.remote_id AS bangle_remote_id
      FROM box_inventory x
      JOIN bangles b ON b.id = x.bangle_id
      WHERE x.is_dirty = 1 AND x.is_deleted = 0
        AND NOT EXISTS (
          SELECT 1 FROM box_sale_outbox o WHERE o.box_inventory_id = x.id
        )
    ''');

    // box_inventory rows need their parent item (bangles) in the cloud first.
    final parentIds = <String>{
      for (final g in groups)
        if (((g['bangle_remote_id'] as String?) ?? '').isNotEmpty)
          g['bangle_remote_id'] as String
    };
    final cloudParents = <String>{};
    if (parentIds.isNotEmpty) {
      try {
        final found = await client
            .from('bangles')
            .select('id')
            .inFilter('id', parentIds.toList());
        for (final f in found) {
          cloudParents.add(f['id'] as String);
        }
      } catch (e) {
        debugPrint('[sync] box_inventory: could not fetch cloud parents: $e');
        throw Exception('box_inventory: could not verify cloud parents');
      }
    }

    var boxErrors = 0;
    for (final group in groups) {
      final parent = (group['bangle_remote_id'] as String?) ?? '';
      if (parent.isEmpty) {
        debugPrint('[sync] box_inventory ${group['id']}: no parent id, skipped');
        continue;
      }

      if (!cloudParents.contains(parent)) {
        final n = await db.update(
          'bangles',
          {'is_dirty': 1},
          where: 'remote_id = ? AND is_deleted = 0',
          whereArgs: [parent],
        );
        debugPrint('[sync] box_inventory ${group['id']}: parent $parent is not '
            'in the cloud (found on this phone: ${n > 0}); '
            '${n > 0 ? 'will retry after the item uploads' : 'ORPHAN, skipped'}');
        continue;
      }

      try {
        var remoteId = group['remote_id'] as String?;
        if (remoteId == null || remoteId.isEmpty) {
          final existing = await client
              .from('box_inventory')
              .select('id')
              .eq('bangle_id', parent)
              .maybeSingle();
          remoteId = existing?['id'] as String? ?? _uuidV4();
        }
        await client.from('box_inventory').upsert({
          'id': remoteId,
          'bangle_id': parent,
          'sealed_boxes': group['sealed_boxes'],
          'configured': group['configured'] == 1,
          'recipe': jsonDecode(group['recipe_json'] as String),
          'open_boxes': jsonDecode(group['open_boxes_json'] as String),
          'updated_at': DateTime.fromMillisecondsSinceEpoch(
                  group['updated_at'] as int)
              .toUtc()
              .toIso8601String(),
        }, onConflict: 'bangle_id');
        await db.update(
          'box_inventory',
          {'remote_id': remoteId, 'is_dirty': 0},
          where: 'id = ?',
          whereArgs: [group['id']],
        );
      } catch (e) {
        boxErrors++;
        debugPrint('[sync] box_inventory ${group['id']} FAILED: $e');
      }
    }
    if (boxErrors > 0) {
      throw Exception('$boxErrors box record(s) could not be uploaded');
    }
  }

  // Clean only if the row was not edited while we were uploading it.
  Future<void> _markClean(Database db, Map<String, dynamic> row) async {
    await db.rawUpdate(
      'UPDATE bangles SET is_dirty = 0 WHERE id = ? AND updated_at IS ?',
      [row['id'], row['updated_at']],
    );
  }

  // ---------------------------------------------------------------------------
  // SALES (outbox): oldest first, stop at the first problem
  // ---------------------------------------------------------------------------
  Future<void> _replayImpl(SyncResult r) async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final hasLsq = await _hasColumn(db, 'bangles', 'last_server_quantity');
    final rows = await db.query('outbox', orderBy: 'created_at ASC, id ASC');
    debugPrint('[sync] outbox ${rows.length} ops');

    for (final row in rows) {
      final outboxId = row['id'] as int;
      final remoteId = row['remote_id'] as String?;
      final delta = (row['delta'] as num?)?.toInt();
      if (remoteId == null || remoteId.isEmpty || delta == null) continue;
      final deltaSets = (row['delta_sets'] as num?)?.toInt() ?? 0;
      final deltaBoxes = (row['delta_boxes'] as num?)?.toInt() ?? 0;

      try {
        await client.rpc(
          'adjust_stock_units',
          params: {
            'p_id': remoteId,
            'p_sets_delta': deltaSets,
            'p_boxes_delta': deltaBoxes,
          },
        );
        await db.delete('outbox', where: 'id = ?', whereArgs: [outboxId]);
        r.salesSent++;
      } catch (e) {
        await db.update(
          'outbox',
          {'attempts': (row['attempts'] as int? ?? 0) + 1},
          where: 'id = ?',
          whereArgs: [outboxId],
        );
        if (e is PostgrestException && _looksLikeRefusal(e)) {
          final handled =
              await _handleRefusal(db, client, row, remoteId, hasLsq, r);
          if (handled) continue;
        }
        rethrow; // network or permission problem: keep order and stop here
      }
    }
    await _replayBoxSaleOutbox(client, db);
  }

  Future<void> _replayBoxSaleOutbox(
    SupabaseClient client,
    Database db,
  ) async {
    final sales = await db.rawQuery('''
      SELECT o.*, x.remote_id AS box_remote_id, b.remote_id AS bangle_remote_id
      FROM box_sale_outbox o
      JOIN box_inventory x ON x.id = o.box_inventory_id
      JOIN bangles b ON b.id = x.bangle_id
      ORDER BY o.created_at, o.id
    ''');
    for (final sale in sales) {
      try {
        await client.rpc('sell_box_stock', params: {
          'p_operation_id': sale['operation_id'],
          'p_bangle_id': sale['bangle_remote_id'],
          'p_mode': sale['mode'],
          'p_color': sale['color'],
          'p_size': sale['size'],
          'p_quantity': sale['quantity'],
        });
        await db.delete(
          'box_sale_outbox',
          where: 'id = ?',
          whereArgs: [sale['id']],
        );
        final pending = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM box_sale_outbox WHERE box_inventory_id = ?',
          [sale['box_inventory_id']],
        ));
        if (pending == 0) {
          await db.update(
            'box_inventory',
            {'is_dirty': 0},
            where: 'id = ?',
            whereArgs: [sale['box_inventory_id']],
          );
        }
      } catch (error) {
        await db.update(
          'box_sale_outbox',
          {'attempts': (sale['attempts'] as int? ?? 0) + 1},
          where: 'id = ?',
          whereArgs: [sale['id']],
        );
        rethrow;
      }
    }
  }

  // The server said "not enough stock". Fix this phone's number.
  Future<bool> _handleRefusal(
    Database db,
    SupabaseClient client,
    Map<String, Object?> row,
    String remoteId,
    bool hasLsq,
    SyncResult r,
  ) async {
    try {
      final server = await client
          .from('bangles')
          .select('sets, boxes, quantity')
          .eq('id', remoteId)
          .maybeSingle();
      if (server == null) return false;
      final serverQty = (server['quantity'] as num?)?.toInt() ?? 0;
      final serverSets = (server['sets'] as num?)?.toInt() ?? 0;
      final serverBoxes = (server['boxes'] as num?)?.toInt() ?? 0;
      final outboxId = row['id'] as int;
      final others = await _pendingStockDelta(
        db,
        remoteId,
        exceptOutboxId: outboxId,
      );
      final sets = max(0, serverSets + others['sets']!);
      final boxes = max(0, serverBoxes + others['boxes']!);
      await db.update(
        'bangles',
        {
          'sets': sets,
          'boxes': boxes,
          'quantity': sets + boxes,
          if (hasLsq) 'last_server_quantity': serverQty,
        },
        where: 'remote_id = ?',
        whereArgs: [remoteId],
      );
      await db.delete('outbox', where: 'id = ?', whereArgs: [outboxId]);
      r.notices.add(
        'Server stock is $serverSets sets and $serverBoxes boxes; the refused sale was not synced.',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _looksLikeRefusal(PostgrestException e) {
    final code = e.code ?? '';
    const notRefusal = {'42501', '42883', 'PGRST202', 'PGRST301', 'PGRST302'};
    if (notRefusal.contains(code)) return false;
    if (code == '23514' || code == 'P0001') return true;
    final m = e.message.toLowerCase();
    return m.contains('insufficient') ||
        m.contains('negative') ||
        m.contains('below 0') ||
        m.contains('not enough');
  }

  // ---------------------------------------------------------------------------
  // PULL
  // ---------------------------------------------------------------------------
  Future<void> _pullImpl(SyncResult r) async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final hasLsq = await _hasColumn(db, 'bangles', 'last_server_quantity');

    final st = await db
        .query('sync_state', where: 'table_name = ?', whereArgs: ['bangles']);
    final last = st.isEmpty ? 0 : (st.first['last_synced_at'] as int? ?? 0);
    final since =
        DateTime.fromMillisecondsSinceEpoch(last).toUtc().toIso8601String();

    // Fetch every page first, then merge in one transaction.
    const pageSize = 200;
    final remote = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final page = await client
          .from('bangles')
          .select()
          .gt('updated_at', since)
          .order('updated_at', ascending: true)
          .order('id', ascending: true)
          .range(from, from + pageSize - 1);
      remote.addAll(page);
      if (page.length < pageSize) break;
      from += pageSize;
    }
    debugPrint('[sync] pull ${remote.length} rows');
    if (remote.isEmpty) {
      await _pullBoxInventory(client, db);
      return;
    }

    var received = 0;
    var maxUpdated = last;

    await db.transaction((txn) async {
      for (final row in remote) {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;

        final updatedMs = _ms(row['updated_at']);
        if (updatedMs > maxUpdated) maxUpdated = updatedMs;

        final isDeleted = row['deleted_at'] != null;
        final serverQty = (row['quantity'] as num?)?.toInt() ?? 0;
        final serverSets = (row['sets'] as num?)?.toInt() ??
            ((row['unit'] as String?)?.toLowerCase() == 'set' ? serverQty : 0);
        final serverBoxes = (row['boxes'] as num?)?.toInt() ??
            ((row['unit'] as String?)?.toLowerCase() == 'packet'
                ? serverQty
                : 0);
        final pending = await _pendingStockDelta(txn, remoteId);
        final shownSets = max(0, serverSets + pending['sets']!);
        final shownBoxes = max(0, serverBoxes + pending['boxes']!);
        final shownQty = shownSets + shownBoxes;
        final newRemotePhoto = _remotePhoto(row, remoteId);
        final embedding = _encodeEmbedding(row['image_embedding']);

        final existing = await txn.query('bangles',
            where: 'remote_id = ?', whereArgs: [remoteId], limit: 1);

        if (existing.isEmpty) {
          if (isDeleted) continue;
          await txn.insert('bangles', {
            'remote_id': remoteId,
            'type': row['type'],
            'color': row['color'],
            'size': row['size'],
            'unit': row['unit'],
            'description': row['description'],
            'imagePath': null,
            'image_remote_path': newRemotePhoto,
            'image_embedding': embedding,
            'quantity': shownQty,
            'sets': shownSets,
            'boxes': shownBoxes,
            if (hasLsq) 'last_server_quantity': serverQty,
            'added_by': row['added_by'],
            'updated_at': updatedMs,
            'is_dirty': 0,
            'is_deleted': 0,
            'createdAt': _ms(row['created_at']),
          });
          received++;
          continue;
        }

        final local = existing.first;
        final dirty = (local['is_dirty'] as int? ?? 0) == 1;

        if (dirty) {
          // Keep this phone's unsent edits, but follow the server for stock.
          await txn.update(
            'bangles',
            {
              'quantity': shownQty,
              'sets': shownSets,
              'boxes': shownBoxes,
              if (hasLsq) 'last_server_quantity': serverQty,
            },
            where: 'id = ?',
            whereArgs: [local['id']],
          );
          continue;
        }

        final oldRemote = local['image_remote_path'] as String?;
        final photo = (newRemotePhoto != null && newRemotePhoto.isNotEmpty)
            ? newRemotePhoto
            : oldRemote;
        final photoChanged = oldRemote != null &&
            oldRemote.isNotEmpty &&
            photo != null &&
            photo != oldRemote;

        await txn.update(
          'bangles',
          {
            'type': row['type'],
            'color': row['color'],
            'size': row['size'],
            'unit': row['unit'],
            'description': row['description'],
            'image_remote_path': photo,
            // Never copy another phone's file path. Only forget our own copy
            // when the cloud photo really changed, so it downloads again.
            if (photoChanged) 'imagePath': null,
            'image_embedding': embedding,
            'quantity': shownQty,
            'sets': shownSets,
            'boxes': shownBoxes,
            if (hasLsq) 'last_server_quantity': serverQty,
            if (row['added_by'] != null) 'added_by': row['added_by'],
            'updated_at': updatedMs,
            'is_deleted': isDeleted ? 1 : 0,
          },
          where: 'id = ?',
          whereArgs: [local['id']],
        );
        received++;
      }

      // Saved in the same transaction: only after the whole merge worked.
      await txn.insert(
        'sync_state',
        {'table_name': 'bangles', 'last_synced_at': maxUpdated},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    r.received += received;
    await _pullBoxInventory(client, db);
  }

  Future<void> _pullBoxInventory(SupabaseClient client, Database db) async {
    final rows = await client.from('box_inventory').select();
    for (final row in rows) {
      final bangleRemoteId = row['bangle_id'] as String;
      final bangleRows = await db.query(
        'bangles',
        columns: ['id'],
        where: 'remote_id = ? AND is_deleted = 0',
        whereArgs: [bangleRemoteId],
        limit: 1,
      );
      if (bangleRows.isEmpty) continue;
      final groupId = row['id'] as String;
      final local = await db.query(
        'box_inventory',
        where: 'remote_id = ?',
        whereArgs: [groupId],
        limit: 1,
      );
      if (local.isNotEmpty && (local.single['is_dirty'] as int? ?? 0) == 1) {
        continue;
      }
      await db.insert(
        'box_inventory',
        {
          'id': groupId,
          'remote_id': groupId,
          'bangle_id': bangleRows.single['id'],
          'sealed_boxes': row['sealed_boxes'],
          'configured': row['configured'] == true ? 1 : 0,
          'recipe_json': jsonEncode(row['recipe'] ?? []),
          'open_boxes_json': jsonEncode(row['open_boxes'] ?? []),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'is_deleted': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // FIRST SYNC (existing local data)
  // ---------------------------------------------------------------------------
  Future<void> firstSync(
      {void Function(int done, int total)? onProgress}) async {
    if (_running) return;
    _running = true;
    try {
      final db = await DbHelper.instance.db;
      final rows = await db.query('bangles', columns: ['id']);
      final total = rows.length;
      var done = 0;
      for (final r in rows) {
        await db.update('bangles', {'is_dirty': 1},
            where: 'id = ?', whereArgs: [r['id']]);
        done++;
        onProgress?.call(done, total);
      }
      await _pushImpl(SyncResult());
      await db.insert(
        'sync_state',
        {
          'table_name': 'first_sync',
          'last_synced_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } finally {
      _running = false;
    }
  }

  // ---------------------------------------------------------------------------
  // PROFILES and PHOTOS
  // ---------------------------------------------------------------------------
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

  /// Returns the saved file path, or null if the download failed.
  Future<String?> downloadPhoto(String remotePath) async {
    try {
      final bytes = await Supabase.instance.client.storage
          .from('bangle-images')
          .download(remotePath);
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory(p.join(dir.path, 'photos'));
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File(p.join(folder.path, p.basename(remotePath)));
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      debugPrint('[photo] download FAILED $remotePath: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // helpers
  // ---------------------------------------------------------------------------
  Future<int> _pendingCount() async {
    final db = await DbHelper.instance.db;
    final a = Sqflite.firstIntValue(await db
            .rawQuery('SELECT COUNT(*) FROM bangles WHERE is_dirty = 1')) ??
        0;
    final b = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM outbox')) ??
        0;
    final c = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM box_sale_outbox')) ??
        0;
    return a + b + c;
  }

  Future<Map<String, int>> _pendingStockDelta(
    DatabaseExecutor ex,
    String remoteId, {
    int? exceptOutboxId,
  }) async {
    final sql = exceptOutboxId == null
        ? 'SELECT COALESCE(SUM(delta_sets), 0) AS s, COALESCE(SUM(delta_boxes), 0) AS b FROM outbox WHERE remote_id = ?'
        : 'SELECT COALESCE(SUM(delta_sets), 0) AS s, COALESCE(SUM(delta_boxes), 0) AS b FROM outbox WHERE remote_id = ? AND id != ?';
    final args = exceptOutboxId == null
        ? <Object?>[remoteId]
        : <Object?>[remoteId, exceptOutboxId];
    final rows = await ex.rawQuery(sql, args);
    return {
      'sets': (rows.first['s'] as num?)?.toInt() ?? 0,
      'boxes': (rows.first['b'] as num?)?.toInt() ?? 0,
    };
  }

  Future<bool> _hasColumn(Database db, String table, String column) async {
    final key = '$table.$column';
    final cached = _colCache[key];
    if (cached != null) return cached;
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final has = info.any((c) => c['name'] == column);
    _colCache[key] = has;
    return has;
  }

  String? _remotePhoto(Map<String, dynamic> row, String remoteId) {
    final direct = (row['image_remote_path'] as String?)?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    // Old rows only have image_path (another phone's file path).
    final legacy = row['image_path'] as String?;
    if (legacy == null || legacy.isEmpty) return null;
    if (p.basename(legacy) != legacy) return '$remoteId.jpg';
    return legacy;
  }

  String? _encodeEmbedding(Object? embedding) {
    if (embedding == null) return null;
    if (embedding is String) return embedding;
    try {
      return jsonEncode(embedding);
    } catch (_) {
      return null;
    }
  }

  int _ms(Object? value) {
    if (value is String) {
      final d = DateTime.tryParse(value);
      if (d != null) return d.millisecondsSinceEpoch;
    }
    return DateTime.now().millisecondsSinceEpoch;
  }

  bool _isUuid(String? s) =>
      s != null &&
      RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
          .hasMatch(s);

  String _uuidV4() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
        '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }
}
