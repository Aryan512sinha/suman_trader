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
import '../state/auth_session.dart';
import '../services/billing_calculations.dart';
import '../services/wholesaler_reminders.dart';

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
  final _knownBillingRows = <(String, String)>{};
  final _billingPushed = <String, int>{};
  SyncStatus status = SyncStatus.ok;
  bool offline = false;
  final changedTables = <String>{};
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
        final warn = warnings.isEmpty
            ? ''
            : ' ${warnings.length} billing records could not sync yet.';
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
  Completer<void>? _idle;
  final Map<String, bool> _colCache = {};

  // ---------------------------------------------------------------------------
  // Main entry point: push, then sales, then pull. Never throws.
  // ---------------------------------------------------------------------------
  Future<SyncResult> sync({bool waitForCurrent = false}) async {
    while (waitForCurrent && _running) {
      await _idle!.future;
    }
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
    _idle = Completer<void>();
    debugPrint('[sync] start');
    try {
      await _step('push', result, () => _pushImpl(result));
      if (AuthSession.instance.role != AppRole.staff) {
        await _step(
            'billing push',
            result,
            () async => pushBillingTables(
                Supabase.instance.client, await DbHelper.instance.db, result));
      }
      await _step('sales', result, () => _replayImpl(result));
      await _step('pull', result, () => _pullImpl(result));
      if (AuthSession.instance.role != AppRole.staff) {
        await _step(
            'billing pull',
            result,
            () async => pullBillingTables(
                Supabase.instance.client, await DbHelper.instance.db, result));
        await refreshWholesalerReminders();
      }
      try {
        result.pending = await _pendingCount();
      } catch (_) {}
    } finally {
      _running = false;
      _idle!.complete();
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
    final elapsed = Stopwatch()..start();
    try {
      await body();
    } catch (e, st) {
      debugPrint('[sync] $name error: $e');
      if (kDebugMode) debugPrintStack(stackTrace: st, maxFrames: 5);
      if (classifyError(e) == SyncErrorType.offline) r.offline = true;
      r.errors.add('$name: ${_describe(e)}');
    } finally {
      debugPrint('[sync] $name took ${elapsed.elapsedMilliseconds} ms');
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
  Future<void> push() async {
    final result = SyncResult();
    await _pushImpl(result);
    if (AuthSession.instance.role != AppRole.staff) {
      await pushBillingTables(
          Supabase.instance.client, await DbHelper.instance.db, result);
    }
  }

  Future<void> pull() async {
    final result = SyncResult();
    await _pullImpl(result);
    if (AuthSession.instance.role != AppRole.staff) {
      await pullBillingTables(
          Supabase.instance.client, await DbHelper.instance.db, result);
    }
  }

  Future<void> replayOutbox() => _replayImpl(SyncResult());

  // ---------------------------------------------------------------------------
  // PUSH
  // ---------------------------------------------------------------------------
  Future<void> _pushImpl(SyncResult r) async =>
      pushStock(Supabase.instance.client, await DbHelper.instance.db, r);

  Future<void> pushStock(SupabaseClient client, Database db, SyncResult r) async {
    final userId = client.auth.currentUser?.id;

    final rows = await db.query('bangles', where: 'is_dirty = 1');
    debugPrint('[sync] push ${rows.length} rows');
    for (var i = 0; i < rows.length; i += 50) {
      final chunk = rows.sublist(i, min(i + 50, rows.length)).map((e) {
        final row = Map<String, dynamic>.from(e);
        // Normalise older local rows that may have null sets/boxes/quantity
        row['sets'] = (row['sets'] as num?)?.toInt() ?? 0;
        row['boxes'] = (row['boxes'] as num?)?.toInt() ?? 0;
        row['quantity'] = (row['quantity'] as num?)?.toInt() ?? 0;
        return row;
      }).toList();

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
      final newRows = <Map<String, dynamic>>[];
      final updates = <(Map<String, dynamic>, Map<String, dynamic>)>[];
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

        if (exists) {
          map.remove('id');
          updates.add((row, map));
        } else {
          payload.add(map);
          newRows.add(row);
        }
      }

      if (payload.isNotEmpty) {
        // A mixed upsert uses one column list for the entire batch.
        await client.from('bangles').insert(payload);
        r.sent += payload.length;
      }

      Future<void> markUploaded(Map<String, dynamic> row) async {
        if (photoFailed.contains(row['id'] as int)) {
          r.warnings.add('A photo could not be uploaded yet.');
          return; // stays dirty, retried on the next sync
        }
        await _markClean(db, row);
      }
      for (final row in newRows) {
        await markUploaded(row);
      }
      for (final (row, changes) in updates) {
        try {
          await client.from('bangles').update(changes).eq('id', row['remote_id']);
          r.sent++;
          await markUploaded(row);
        } catch (error) {
          _billingRowFailure(r, 'bangles', row['id'], 'push', error);
        }
      }
    }
    await pushBoxInventory(client, db);
  }

  Future<void> pushBillingTables(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    result._knownBillingRows.clear();
    for (final (table, push) in [
      ('wholesalers', _pushBillingWholesalers),
      ('supplier_purchases', _pushSupplierPurchases),
      ('supplier_purchase_payments', _pushSupplierPurchasePayments),
      ('bills', _pushBillingBills),
      ('bill_items', _pushBillingItems),
      ('payments', _pushBillingPayments),
    ]) {
      final before = result.sent;
      await _step('$table push', result, () => push(client, db, result));
      result._billingPushed[table] = result.sent - before;
    }
  }

  Future<String> _ensureBillingRemoteId(
    Database db,
    String table,
    Map<String, Object?> row,
  ) async {
    final existing = row['remote_id'] as String?;
    if (existing != null && existing.isNotEmpty) return existing;
    final id = _uuidV4();
    await db.update(
      table,
      {'remote_id': id},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    return id;
  }

  String _billingTimestamp(Object? value) {
    final ms =
        value is num ? value.toInt() : DateTime.now().millisecondsSinceEpoch;
    return DateTime.fromMillisecondsSinceEpoch(ms).toUtc().toIso8601String();
  }

  String? _billingDate(Object? value) {
    if (value is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.toInt())
        .toIso8601String()
        .split('T')
        .first;
  }

  int? _billingDateMs(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return DateTime.tryParse(value.toString())?.millisecondsSinceEpoch;
  }

  bool _isBillingDeleted(Map<String, Object?> row) => row['deleted_at'] != null;

  void _billingRowFailure(
    SyncResult result,
    String table,
    Object? id,
    String action,
    Object error,
  ) {
    debugPrint('[sync] $table row $id $action failed: $error');
    if (error is PostgrestException && error.code == '23503') {
      result.warnings.add('$table row $id is waiting for a parent.');
      return;
    }
    if (classifyError(error) == SyncErrorType.offline) result.offline = true;
    result.errors.add('$table row $id: ${_describe(error)}');
  }

  void _billingDeferred(
      SyncResult result, String table, Object? id, String parent) {
    final message = '$table row $id is waiting for $parent.';
    result.warnings.add(message);
    debugPrint('[sync] $message');
  }

  Future<bool> _remoteBillingRowExists(
    SupabaseClient client,
    String table,
    String id,
    SyncResult result,
  ) async {
    if (result._knownBillingRows.contains((table, id))) return true;
    final rows = await client.from(table).select('id').eq('id', id).limit(1);
    if (rows.isNotEmpty) result._knownBillingRows.add((table, id));
    return rows.isNotEmpty;
  }

  Future<void> _markBillingClean(
    Database db,
    String table,
    Map<String, Object?> row,
  ) async {
    await db.rawUpdate(
      'UPDATE "$table" SET is_dirty = 0 WHERE id = ? AND updated_at IS ?',
      [row['id'], row['updated_at']],
    );
  }

  Future<void> _pushBillingWholesalers(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows = await db.query('wholesalers', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id = await _ensureBillingRemoteId(db, 'wholesalers', row);
        final deleted = _isBillingDeleted(row);
        await client.from('wholesalers').upsert({
          'id': id,
          'name': row['name'] as String? ?? '',
          'firm_name': row['firm_name'],
          'gst_no': row['gst_no'],
          'phone': row['phone'],
          'address': row['address'],
          'expected_pay_date': _billingDate(row['expected_pay_date']),
          'opening_due': (row['opening_due'] as num?)?.toDouble() ?? 0,
          if (row['collection_schedule'] case final String schedule)
            'collection_schedule': jsonDecode(schedule),
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': deleted ? _billingTimestamp(row['deleted_at']) : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'wholesalers', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(result, 'wholesalers', row['id'], 'push', error);
      }
    }
  }

  Future<void> _pushSupplierPurchases(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows = await db.query('supplier_purchases', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id = await _ensureBillingRemoteId(db, 'supplier_purchases', row);
        await client.from('supplier_purchases').upsert({
          'id': id,
          if (row['supplier_key'] != null) 'supplier_key': row['supplier_key'],
          'firm_name': row['firm_name'],
          'location': row['location'],
          'phone': row['phone'],
          'bangle_description': row['bangle_description'],
          'quantity': row['quantity'],
          'total_amount': (row['total_amount'] as num?)?.toDouble() ?? 0,
          'delivered_at': _billingDate(row['delivered_at']),
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': _isBillingDeleted(row)
              ? _billingTimestamp(row['deleted_at'])
              : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'supplier_purchases', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(
            result, 'supplier_purchases', row['id'], 'push', error);
      }
    }
  }

  Future<void> _pushSupplierPurchasePayments(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows =
        await db.query('supplier_purchase_payments', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id =
            await _ensureBillingRemoteId(db, 'supplier_purchase_payments', row);
        final parents = await db.query(
          'supplier_purchases',
          columns: ['remote_id'],
          where: 'id = ?',
          whereArgs: [row['supplier_purchase_id']],
          limit: 1,
        );
        final parentId =
            parents.isEmpty ? null : parents.single['remote_id'] as String?;
        if (parentId == null ||
            !await _remoteBillingRowExists(
                client, 'supplier_purchases', parentId, result)) {
          _billingDeferred(
              result, 'supplier_purchase_payments', row['id'], 'its purchase');
          continue;
        }
        await client.from('supplier_purchase_payments').upsert({
          'id': id,
          'supplier_purchase_id': parentId,
          'amount': (row['amount'] as num?)?.toDouble() ?? 0,
          'mode': row['mode'] == 'online' ? 'online' : 'cash',
          'paid_on': _billingTimestamp(row['paid_on']),
          'note': row['note'],
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': _isBillingDeleted(row)
              ? _billingTimestamp(row['deleted_at'])
              : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'supplier_purchase_payments', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(
            result, 'supplier_purchase_payments', row['id'], 'push', error);
      }
    }
  }

  Future<void> _pushBillingBills(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows = await db.query('local_bills', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id = await _ensureBillingRemoteId(db, 'local_bills', row);
        final deleted = _isBillingDeleted(row);

        String? wholesalerRemoteId;
        final wholesalerId = row['wholesaler_id'] as int?;
        if (wholesalerId != null) {
          final parents = await db.query(
            'wholesalers',
            columns: ['remote_id'],
            where: 'id = ?',
            whereArgs: [wholesalerId],
            limit: 1,
          );
          wholesalerRemoteId =
              parents.isEmpty ? null : parents.single['remote_id'] as String?;
          if (wholesalerRemoteId == null ||
              !await _remoteBillingRowExists(
                client,
                'wholesalers',
                wholesalerRemoteId,
                result,
              )) {
            _billingDeferred(result, 'bills', row['id'], 'its wholesaler');
            continue;
          }
        } else if (row['customer_type'] == 'wholesaler' && !deleted) {
          _billingDeferred(result, 'bills', row['id'], 'its wholesaler');
          continue;
        }

        await client.from('bills').upsert({
          'id': id,
          'customer_type': row['customer_type'] as String? ?? 'retail',
          'wholesaler_id': wholesalerRemoteId,
          'customer_name': row['customer_name'] as String? ?? '',
          'subtotal': (row['subtotal'] as num?)?.toDouble() ?? 0,
          'transportation_charge':
              (row['transportation_charge'] as num?)?.toDouble() ?? 0,
          'packing_charge': (row['packing_charge'] as num?)?.toDouble() ?? 0,
          'discount_percent':
              (row['discount_percent'] as num?)?.toDouble() ?? 0,
          'total': (row['total'] as num?)?.toDouble() ?? 0,
          'paid': (row['paid_amount'] as num?)?.toDouble() ?? 0,
          'due': (row['due_amount'] as num?)?.toDouble() ?? 0,
          'payment_mode':
              row['payment_mode'] == 'online' ? 'online' : defaultPaymentMode,
          'will_pay_on': row['will_pay_on'] == null
              ? null
              : _billingTimestamp(row['will_pay_on']),
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': deleted ? _billingTimestamp(row['deleted_at']) : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'local_bills', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(result, 'bills', row['id'], 'push', error);
      }
    }
  }

  Future<void> _pushBillingItems(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows = await db.query('local_bill_items', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id = await _ensureBillingRemoteId(db, 'local_bill_items', row);
        final deleted = _isBillingDeleted(row);

        final bills = await db.query(
          'local_bills',
          columns: ['remote_id'],
          where: 'id = ?',
          whereArgs: [row['bill_id']],
          limit: 1,
        );
        final billRemoteId =
            bills.isEmpty ? null : bills.single['remote_id'] as String?;
        if (billRemoteId == null ||
            !await _remoteBillingRowExists(
                client, 'bills', billRemoteId, result)) {
          _billingDeferred(result, 'bill_items', row['id'], 'its bill');
          continue;
        }

        final bangleId = row['bangle_id'] as int?;
        final bangles = bangleId == null
            ? <Map<String, Object?>>[]
            : await db.query(
                'bangles',
                columns: ['remote_id'],
                where: 'id = ?',
                whereArgs: [bangleId],
                limit: 1,
              );
        final bangleRemoteId =
            bangles.isEmpty ? null : bangles.single['remote_id'] as String?;
        if (bangleRemoteId == null ||
            !await _remoteBillingRowExists(
                client, 'bangles', bangleRemoteId, result)) {
          _billingDeferred(result, 'bill_items', row['id'], 'its bangle');
          continue;
        }

        await client.from('bill_items').upsert({
          'id': id,
          'bill_id': billRemoteId,
          'bangle_id': bangleRemoteId,
          'type': row['description'] as String? ?? '',
          'colour': row['color'] as String? ?? '',
          'size': row['size'] as String? ?? '',
          'unit': row['unit'] as String? ?? '',
          'sets': (row['sets'] as num?)?.toInt() ?? 0,
          'boxes': (row['boxes'] as num?)?.toInt() ?? 0,
          'price': (row['unit_price'] as num?)?.toDouble() ?? 0,
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': deleted ? _billingTimestamp(row['deleted_at']) : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'local_bill_items', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(result, 'bill_items', row['id'], 'push', error);
      }
    }
  }

  Future<void> _pushBillingPayments(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final rows = await db.query('payments', where: 'is_dirty = 1');
    for (final row in rows) {
      try {
        final id = await _ensureBillingRemoteId(db, 'payments', row);
        final deleted = _isBillingDeleted(row);
        final exists =
            await _remoteBillingRowExists(client, 'payments', id, result);

        final wholesalerId = row['wholesaler_id'] as int?;
        final wholesalers = wholesalerId == null
            ? <Map<String, Object?>>[]
            : await db.query(
                'wholesalers',
                columns: ['remote_id'],
                where: 'id = ?',
                whereArgs: [wholesalerId],
                limit: 1,
              );
        final wholesalerRemoteId = wholesalers.isEmpty
            ? null
            : wholesalers.single['remote_id'] as String?;
        if (wholesalerRemoteId == null ||
            !await _remoteBillingRowExists(
              client,
              'wholesalers',
              wholesalerRemoteId,
              result,
            )) {
          _billingDeferred(result, 'payments', row['id'], 'its wholesaler');
          continue;
        }

        String? billRemoteId;
        final billId = row['bill_id'] as int?;
        if (billId != null) {
          final bills = await db.query(
            'local_bills',
            columns: ['remote_id'],
            where: 'id = ?',
            whereArgs: [billId],
            limit: 1,
          );
          billRemoteId =
              bills.isEmpty ? null : bills.single['remote_id'] as String?;
          if (billRemoteId == null ||
              !await _remoteBillingRowExists(
                  client, 'bills', billRemoteId, result)) {
            _billingDeferred(result, 'payments', row['id'], 'its bill');
            continue;
          }
        }

        // An untouched upfront receipt may have already synced from another
        // device. Pull its current state, including edits or a tombstone.
        if (!deleted &&
            exists &&
            id == billRemoteId &&
            row['updated_at'] == row['created_at']) {
          await _markBillingClean(db, 'payments', row);
          continue;
        }
        // A legacy device may have missed payments that were already synced
        // for this bill. Apply the migration's no-receipts guard in the cloud too.
        if (!exists &&
            !deleted &&
            billRemoteId != null &&
            row['is_backfilled'] == 1 &&
            row['updated_at'] == row['created_at']) {
          final cloudPayments = await client
              .from('payments')
              .select('id')
              .eq('bill_id', billRemoteId)
              .limit(1);
          if (cloudPayments.isNotEmpty) {
            await db.update(
              'payments',
              {
                'deleted_at': DateTime.now().millisecondsSinceEpoch,
                'is_deleted': 1,
                'is_dirty': 0
              },
              where: 'id = ?',
              whereArgs: [row['id']],
            );
            continue;
          }
        }
        final mode = row['mode'] == 'online' ? 'online' : defaultPaymentMode;
        await client.from('payments').upsert({
          'id': id,
          'wholesaler_id': wholesalerRemoteId,
          'bill_id': billRemoteId,
          'amount': (row['amount'] as num?)?.toDouble() ?? 0,
          'mode': mode,
          'paid_on': _billingTimestamp(row['paid_on']),
          if (row['collection_at'] != null)
            'collection_at': _billingTimestamp(row['collection_at']),
          'note': row['note'],
          'created_at': _billingTimestamp(row['created_at']),
          'deleted_at': deleted ? _billingTimestamp(row['deleted_at']) : null,
        }, onConflict: 'id');
        await _markBillingClean(db, 'payments', row);
        result.sent++;
      } catch (error) {
        _billingRowFailure(result, 'payments', row['id'], 'push', error);
      }
    }
  }

  Future<void> pushBoxInventory(SupabaseClient client, Database db) async {
    final pendingGroups = await db.rawQuery('''
      SELECT DISTINCT x.*, b.remote_id AS bangle_remote_id
      FROM box_inventory x
      JOIN bangles b ON b.id = x.bangle_id
      WHERE x.is_deleted = 0 AND (
        EXISTS (SELECT 1 FROM box_sale_outbox o WHERE o.box_inventory_id = x.id)
        OR EXISTS (
          SELECT 1 FROM box_correction_outbox o WHERE o.box_inventory_id = x.id
        )
      )
    ''');
    for (final group in pendingGroups) {
      final parent = group['bangle_remote_id'] as String?;
      if (parent == null || parent.isEmpty) continue;
      try {
        final cloud = await client
            .from('box_inventory')
            .select('id')
            .eq('bangle_id', parent)
            .maybeSingle();
        if (cloud != null) continue;

        final remoteId = (group['remote_id'] as String?)?.isNotEmpty == true
            ? group['remote_id'] as String
            : _uuidV4();
        await client.from('box_inventory').upsert({
          'id': remoteId,
          'bangle_id': parent,
          'sealed_boxes': group['sealed_boxes'],
          'configured': group['configured'] == 1,
          'is_bundle': group['is_bundle'] == 1,
          'recipe': jsonDecode(group['recipe_json'] as String),
          'open_boxes': jsonDecode(group['open_boxes_json'] as String),
          'updated_at':
              DateTime.fromMillisecondsSinceEpoch(group['updated_at'] as int)
                  .toUtc()
                  .toIso8601String(),
        }, onConflict: 'bangle_id');
        await db.transaction((txn) async {
          await txn.delete(
            'box_sale_outbox',
            where: 'box_inventory_id = ?',
            whereArgs: [group['id']],
          );
          await txn.delete(
            'box_correction_outbox',
            where: 'box_inventory_id = ?',
            whereArgs: [group['id']],
          );
          await txn.update(
            'box_inventory',
            {'remote_id': remoteId, 'is_dirty': 0},
            where: 'id = ? AND updated_at = ?',
            whereArgs: [group['id'], group['updated_at']],
          );
        });
      } catch (error) {
        debugPrint(
            '[sync] initial box_inventory ${group['id']} upload failed: $error');
        rethrow;
      }
    }

    final groups = await db.rawQuery('''
      SELECT x.*, b.remote_id AS bangle_remote_id
      FROM box_inventory x
      JOIN bangles b ON b.id = x.bangle_id
      WHERE x.is_dirty = 1 AND x.is_deleted = 0
        AND NOT EXISTS (
          SELECT 1 FROM box_sale_outbox o WHERE o.box_inventory_id = x.id
        )
        AND NOT EXISTS (
          SELECT 1 FROM box_correction_outbox o WHERE o.box_inventory_id = x.id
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
        debugPrint(
            '[sync] box_inventory ${group['id']}: no parent id, skipped');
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
          'is_bundle': group['is_bundle'] == 1,
          'recipe': jsonDecode(group['recipe_json'] as String),
          'open_boxes': jsonDecode(group['open_boxes_json'] as String),
          'updated_at':
              DateTime.fromMillisecondsSinceEpoch(group['updated_at'] as int)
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
    await _replayBoxCorrectionOutbox(client, db);
  }

  Future<void> _replayBoxCorrectionOutbox(
    SupabaseClient client,
    Database db,
  ) async {
    final corrections = await db.rawQuery('''
      SELECT o.*, x.updated_at AS box_updated_at,
             b.remote_id AS bangle_remote_id, b.updated_at AS bangle_updated_at
      FROM box_correction_outbox o
      JOIN box_inventory x ON x.id = o.box_inventory_id
      JOIN bangles b ON b.id = x.bangle_id
      ORDER BY o.created_at, o.id
    ''');
    for (final correction in corrections) {
      try {
        final bangleRemoteId = correction['bangle_remote_id'] as String?;
        if (bangleRemoteId == null || bangleRemoteId.isEmpty) {
          throw StateError(
              'Cannot sync a box correction without its stock ID.');
        }
        await client.rpc('correct_box_stock', params: {
          'p_operation_id': correction['operation_id'],
          'p_bangle_id': bangleRemoteId,
          'p_action': correction['action'],
          'p_color': correction['color'],
          'p_size': correction['size'],
          'p_box_id': correction['box_id'],
          'p_open_sealed': correction['opened_sealed'] == 1,
        });
        await db.delete(
          'box_correction_outbox',
          where: 'id = ?',
          whereArgs: [correction['id']],
        );
        final pending = Sqflite.firstIntValue(await db.rawQuery(
              '''
              SELECT
                (SELECT COUNT(*) FROM box_sale_outbox WHERE box_inventory_id = ?) +
                (SELECT COUNT(*) FROM box_correction_outbox WHERE box_inventory_id = ?)
              ''',
              [correction['box_inventory_id'], correction['box_inventory_id']],
            )) ??
            0;
        if (pending == 0) {
          await db.update(
            'box_inventory',
            {'is_dirty': 0},
            where: 'id = ? AND updated_at = ?',
            whereArgs: [
              correction['box_inventory_id'],
              correction['box_updated_at']
            ],
          );
          await db.update(
            'bangles',
            {'is_dirty': 0},
            where: 'remote_id = ? AND updated_at = ?',
            whereArgs: [
              bangleRemoteId,
              correction['bangle_updated_at'],
            ],
          );
        }
      } catch (error) {
        await db.update(
          'box_correction_outbox',
          {'attempts': (correction['attempts'] as int? ?? 0) + 1},
          where: 'id = ?',
          whereArgs: [correction['id']],
        );
        rethrow;
      }
    }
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
        debugPrint(
          '[sync] box sale ${sale['operation_id']} for stock '
          '${sale['bangle_remote_id']} failed: ${_describe(error)}',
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
      r.changedTables.add('bangles');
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
      await _pullBoxInventory(client, db, r);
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
          // Preserve pending edits while applying the server's stock count.
          final counts = {
            'quantity': shownQty,
            'sets': shownSets,
            'boxes': shownBoxes,
            if (hasLsq) 'last_server_quantity': serverQty,
          };
          if (!_sameValues(local, counts)) {
            await txn.update('bangles', counts,
                where: 'id = ?', whereArgs: [local['id']]);
            received++;
          }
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

        final values = <String, Object?>{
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
        };
        if (_sameValues(local, values)) continue;
        await txn.update('bangles', values,
            where: 'id = ?', whereArgs: [local['id']]);
        received++;
      }

      // Saved in the same transaction: only after the whole merge worked.
      if (maxUpdated > last) {
        await txn.insert(
          'sync_state',
          {'table_name': 'bangles', 'last_synced_at': maxUpdated},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    if (received > 0) r.changedTables.add('bangles');
    r.received += received;
    await _pullBoxInventory(client, db, r);
  }

  Future<void> pullBillingTables(
    SupabaseClient client,
    Database db,
    SyncResult result,
  ) async {
    final errorsBefore = result.errors.length;
    final warningsBefore = result.warnings.length;
    for (final (table, apply) in [
      ('wholesalers', _pullBillingWholesalers),
      ('supplier_purchases', _pullSupplierPurchases),
      ('supplier_purchase_payments', _pullSupplierPurchasePayments),
      ('bills', _pullBillingBills),
      (
        'bill_items',
        (DatabaseExecutor db, List<Map<String, dynamic>> rows,
                SyncResult result) =>
            _pullBillingItems(client, db, rows, result)
      ),
      ('payments', _pullBillingPayments),
    ]) {
      final before = result.received;
      await _step('$table pull', result, () async {
        final state = await db
            .query('sync_state', where: 'table_name = ?', whereArgs: [table]);
        final last =
            state.isEmpty ? 0 : state.single['last_synced_at'] as int? ?? 0;
        final rows = await _fetchBillingRows(client, table, last);
        if (rows.isEmpty) return;
        final issues = result.errors.length + result.warnings.length;
        await db.transaction((txn) async {
          await apply(txn, rows, result);
          if (result.errors.length + result.warnings.length != issues) return;
          var latest = last;
          for (final row in rows) {
            latest = max(latest, _billingDateMs(row['updated_at']) ?? 0);
          }
          if (latest > last) {
            await txn.insert(
                'sync_state',
                {
                  'table_name': table,
                  'last_synced_at': latest,
                },
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        });
      });
      debugPrint('[sync] $table pushed ${result._billingPushed[table] ?? 0} / '
          'pulled ${result.received - before}');
    }
    if (result.errors.length == errorsBefore &&
        result.warnings.length == warningsBefore) {
      final pending = await db.query('receipt_repairs');
      if (pending.isNotEmpty) {
        await db.transaction((txn) async {
          for (final row in pending) {
            final id = row['bill_id'] as int;
            await DbHelper.backfillBillReceipts(txn,
                billId: id, imported: true);
            await txn.delete('receipt_repairs',
                where: 'bill_id = ?', whereArgs: [id]);
          }
        });
        result.changedTables.add('payments');
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchBillingRows(
    SupabaseClient client,
    String table,
    int last,
  ) async {
    const pageSize = 200;
    const overlap = Duration(minutes: 2);
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += pageSize) {
      final query = client.from(table).select();
      final filtered = last == 0
          ? query
          : query.gte(
              'updated_at', _billingTimestamp(last - overlap.inMilliseconds));
      final page = await filtered
          .order('updated_at', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + pageSize - 1);
      rows.addAll(page);
      if (page.length < pageSize) return rows;
    }
  }

  Future<void> _pullBillingWholesalers(
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final existing = await db.query(
          'wholesalers',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty &&
            (existing.single['is_dirty'] as int? ?? 0) == 1) {
          continue;
        }
        final values = <String, Object?>{
          'remote_id': remoteId,
          'name': row['name'] as String? ?? '',
          'firm_name': row['firm_name'],
          'gst_no': row['gst_no'],
          'phone': row['phone'],
          'address': row['address'],
          'expected_pay_date': _billingDateMs(row['expected_pay_date']),
          'opening_due': (row['opening_due'] as num?)?.toDouble() ?? 0,
          if (row.containsKey('collection_schedule'))
            'collection_schedule': row['collection_schedule'] == null
                ? null
                : jsonEncode(row['collection_schedule']),
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'is_deleted': row['deleted_at'] == null ? 0 : 1,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          if (values['deleted_at'] != null) continue;
          // A prior pull may have saved the wholesaler before its bill picker entry failed.
          final linked = await db.query('bill_customers',
              where: 'wholesaler_id = ?',
              whereArgs: [existing.single['id']],
              limit: 1);
          if (linked.isNotEmpty &&
              ['name', 'firm_name', 'gst_no', 'phone', 'address']
                  .every((key) => linked.single[key] == values[key])) {
            continue;
          }
        }
        final int localId;
        if (existing.isEmpty) {
          localId = await db.insert('wholesalers', values);
        } else {
          localId = existing.single['id'] as int;
          await db.update(
            'wholesalers',
            values,
            where: 'id = ?',
            whereArgs: [localId],
          );
        }
        if (values['deleted_at'] == null) {
          final customer = {
            'name': values['name'],
            'firm_name': values['firm_name'],
            'gst_no': values['gst_no'],
            'phone': values['phone'],
            'address': values['address'],
          };
          final changed = await db.update('bill_customers', customer,
              where: 'wholesaler_id = ?',
              whereArgs: [localId],
              conflictAlgorithm: ConflictAlgorithm.ignore);
          if (changed == 0) {
            await db.insert(
                'bill_customers',
                {
                  ...customer,
                  'wholesaler_id': localId,
                  'customer_type': 'wholesaler',
                  'created_at': values['created_at'],
                },
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
        result.changedTables.add('wholesalers');
        result.received++;
      } catch (error) {
        _billingRowFailure(result, 'wholesalers', row['id'], 'pull', error);
      }
    }
  }

  Future<void> _pullSupplierPurchases(
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final existing = await db.query(
          'supplier_purchases',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty && existing.single['is_dirty'] == 1) continue;
        final values = <String, Object?>{
          'remote_id': remoteId,
          'firm_name': row['firm_name'] as String? ?? '',
          'location': row['location'],
          'phone': row['phone'],
          'bangle_description': row['bangle_description'] as String? ?? '',
          if (row.containsKey('supplier_key')) 'supplier_key': row['supplier_key'],
          'quantity': (row['quantity'] as num?)?.toInt() ?? 0,
          'total_amount': (row['total_amount'] as num?)?.toDouble() ?? 0,
          'delivered_at': _billingDateMs(row['delivered_at']),
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          continue;
        }
        if (existing.isEmpty) {
          await db.insert('supplier_purchases', values);
        } else {
          await db.update(
            'supplier_purchases',
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
        result.changedTables.add('supplier_purchases');
        result.received++;
      } catch (error) {
        _billingRowFailure(
            result, 'supplier_purchases', row['id'], 'pull', error);
      }
    }
  }

  Future<void> _pullSupplierPurchasePayments(
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final remotePurchaseId = row['supplier_purchase_id'] as String?;
        final parents = remotePurchaseId == null
            ? <Map<String, Object?>>[]
            : await db.query(
                'supplier_purchases',
                columns: ['id'],
                where: 'remote_id = ?',
                whereArgs: [remotePurchaseId],
                limit: 1,
              );
        if (parents.isEmpty) {
          _billingDeferred(
              result, 'supplier_purchase_payments', remoteId, 'its purchase');
          continue;
        }
        final existing = await db.query(
          'supplier_purchase_payments',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty && existing.single['is_dirty'] == 1) continue;
        final values = <String, Object?>{
          'remote_id': remoteId,
          'supplier_purchase_id': parents.single['id'],
          'amount': (row['amount'] as num?)?.toDouble() ?? 0,
          'mode': row['mode'] == 'online' ? 'online' : 'cash',
          'paid_on': _billingDateMs(row['paid_on']) ?? _ms(row['created_at']),
          'note': row['note'],
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          continue;
        }
        if (existing.isEmpty) {
          await db.insert('supplier_purchase_payments', values);
        } else {
          await db.update(
            'supplier_purchase_payments',
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
        result.changedTables.add('supplier_purchase_payments');
        result.received++;
      } catch (error) {
        _billingRowFailure(
            result, 'supplier_purchase_payments', row['id'], 'pull', error);
      }
    }
  }

  Future<void> _pullBillingBills(
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final existing = await db.query(
          'local_bills',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty &&
            (existing.single['is_dirty'] as int? ?? 0) == 1) {
          continue;
        }

        final customerType = (row['customer_type'] as String?) == 'wholesaler'
            ? 'wholesaler'
            : 'retail';
        int? wholesalerId;
        if (row['wholesaler_id'] != null) {
          final wholesalers = await db.query(
            'wholesalers',
            where: 'remote_id = ?',
            whereArgs: [row['wholesaler_id']],
            limit: 1,
          );
          if (wholesalers.isEmpty) {
            _billingDeferred(result, 'bills', row['id'], 'its wholesaler');
            continue;
          }
          wholesalerId = wholesalers.single['id'] as int;
        } else if (customerType == 'wholesaler') {
          _billingDeferred(result, 'bills', row['id'], 'its wholesaler');
          continue;
        }

        final customerName = row['customer_name'] as String? ?? '';
        List<Map<String, Object?>> customers;
        if (wholesalerId != null) {
          customers = await db.query(
            'bill_customers',
            where: 'wholesaler_id = ?',
            whereArgs: [wholesalerId],
            limit: 1,
          );
          if (customers.isEmpty) {
            customers = await db.query(
              'bill_customers',
              where: 'customer_type = ? AND name = ? COLLATE NOCASE',
              whereArgs: [customerType, customerName],
              limit: 1,
            );
          }
        } else {
          customers = await db.query(
            'bill_customers',
            where: 'customer_type = ? AND name = ? COLLATE NOCASE',
            whereArgs: [customerType, customerName],
            limit: 1,
          );
        }
        int customerId;
        if (customers.isNotEmpty) {
          customerId = customers.single['id'] as int;
          if (wholesalerId != null &&
              customers.single['wholesaler_id'] != wholesalerId) {
            await db.update(
              'bill_customers',
              {'wholesaler_id': wholesalerId},
              where: 'id = ?',
              whereArgs: [customerId],
            );
          }
        } else {
          customerId = await db.insert('bill_customers', {
            'customer_type': customerType,
            'name': customerName,
            'wholesaler_id': wholesalerId,
            'created_at': _ms(row['created_at']),
          });
        }

        final values = <String, Object?>{
          'remote_id': remoteId,
          'customer_id': customerId,
          'customer_type': customerType,
          'customer_name': customerName,
          'wholesaler_id': wholesalerId,
          'total': (row['total'] as num?)?.toDouble() ?? 0,
          'subtotal': (row['subtotal'] as num?)?.toDouble() ?? 0,
          'transportation_charge':
              (row['transportation_charge'] as num?)?.toDouble() ?? 0,
          'packing_charge': (row['packing_charge'] as num?)?.toDouble() ?? 0,
          'discount_percent':
              (row['discount_percent'] as num?)?.toDouble() ?? 0,
          'discount_amount': max(
                  0,
                  ((row['subtotal'] as num?) ?? 0) -
                      ((row['total'] as num?) ?? 0))
              .toDouble(),
          'paid_amount': (row['paid'] as num?)?.toDouble() ?? 0,
          'due_amount': (row['due'] as num?)?.toDouble() ?? 0,
          'payment_mode': row['payment_mode'],
          'will_pay_on': _billingDateMs(row['will_pay_on']),
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'is_deleted': row['deleted_at'] == null ? 0 : 1,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          continue;
        }
        final int localBillId;
        if (existing.isEmpty) {
          localBillId = await db.insert('local_bills', values);
        } else {
          localBillId = existing.single['id'] as int;
          await db.update(
            'local_bills',
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
        if ((values['paid_amount'] as double) > 0 &&
            wholesalerId != null &&
            values['deleted_at'] == null) {
          await db.insert('receipt_repairs', {'bill_id': localBillId},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        result.changedTables.add('local_bills');
        result.received++;
      } catch (error) {
        _billingRowFailure(result, 'bills', row['id'], 'pull', error);
      }
    }
  }

  Future<void> _pullBillingItems(
    SupabaseClient client,
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final bills = await db.query(
          'local_bills',
          where: 'remote_id = ?',
          whereArgs: [row['bill_id']],
          limit: 1,
        );
        if (bills.isEmpty) {
          _billingDeferred(result, 'bill_items', row['id'], 'its bill');
          continue;
        }
        final bangleRows = await db.query(
          'bangles',
          columns: ['id'],
          where: 'remote_id = ?',
          whereArgs: [row['bangle_id']],
          limit: 1,
        );
        int bangleId;
        if (bangleRows.isNotEmpty) {
          bangleId = bangleRows.single['id'] as int;
        } else {
          final remoteBangleId = row['bangle_id'] as String?;
          final archived = remoteBangleId == null
              ? null
              : await client
                  .from('bangles')
                  .select('id,deleted_at')
                  .eq('id', remoteBangleId)
                  .maybeSingle();
          if (archived == null || archived['deleted_at'] == null) {
            _billingDeferred(result, 'bill_items', row['id'], 'its bangle');
            continue;
          }
          // An archived stock item can still be referenced by a historical bill.
          bangleId = await db.insert('bangles', {
            'remote_id': remoteBangleId,
            'is_deleted': 1,
            'is_dirty': 0,
          });
        }
        final existing = await db.query(
          'local_bill_items',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty &&
            (existing.single['is_dirty'] as int? ?? 0) == 1) {
          continue;
        }
        final sets = (row['sets'] as num?)?.toInt() ?? 0;
        final boxes = (row['boxes'] as num?)?.toInt() ?? 0;
        final price = (row['price'] as num?)?.toDouble() ?? 0;
        final values = <String, Object?>{
          'remote_id': remoteId,
          'bill_id': bills.single['id'],
          'bangle_id': bangleId,
          'description': row['type'] as String? ?? '',
          'color': row['colour'] as String? ?? '',
          'size': row['size'] as String? ?? '',
          'unit': row['unit'] as String? ?? '',
          'sets': sets,
          'boxes': boxes,
          'quantity': sets + boxes,
          'unit_price': price,
          'line_total': price * (sets + boxes),
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'is_deleted': row['deleted_at'] == null ? 0 : 1,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          continue;
        }
        if (existing.isEmpty) {
          await db.insert('local_bill_items', values);
        } else {
          await db.update(
            'local_bill_items',
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
        result.changedTables.add('local_bill_items');
        result.received++;
      } catch (error) {
        _billingRowFailure(result, 'bill_items', row['id'], 'pull', error);
      }
    }
  }

  Future<void> _pullBillingPayments(
    DatabaseExecutor db,
    List<Map<String, dynamic>> rows,
    SyncResult result,
  ) async {
    for (final row in rows) {
      try {
        final remoteId = row['id'] as String?;
        if (remoteId == null || remoteId.isEmpty) continue;
        final wholesalers = await db.query(
          'wholesalers',
          where: 'remote_id = ?',
          whereArgs: [row['wholesaler_id']],
          limit: 1,
        );
        if (wholesalers.isEmpty) {
          _billingDeferred(result, 'payments', row['id'], 'its wholesaler');
          continue;
        }
        int? billId;
        if (row['bill_id'] != null) {
          final bills = await db.query(
            'local_bills',
            where: 'remote_id = ?',
            whereArgs: [row['bill_id']],
            limit: 1,
          );
          if (bills.isEmpty) {
            _billingDeferred(result, 'payments', row['id'], 'its bill');
            continue;
          }
          billId = bills.single['id'] as int;
        }
        final existing = await db.query(
          'payments',
          where: 'remote_id = ?',
          whereArgs: [remoteId],
          limit: 1,
        );
        if (existing.isNotEmpty &&
            (existing.single['is_dirty'] as int? ?? 0) == 1) {
          continue;
        }
        final values = <String, Object?>{
          'remote_id': remoteId,
          'wholesaler_id': wholesalers.single['id'],
          'bill_id': billId,
          'amount': (row['amount'] as num?)?.toDouble() ?? 0,
          'mode': row['mode'] == 'online' ? 'online' : defaultPaymentMode,
          'paid_on': _ms(row['paid_on']),
          if (row.containsKey('collection_at'))
            'collection_at': _billingDateMs(row['collection_at']),
          'note': row['note'],
          'created_at': _ms(row['created_at']),
          'updated_at': _ms(row['updated_at']),
          'is_dirty': 0,
          'is_deleted': row['deleted_at'] == null ? 0 : 1,
          'deleted_at': _billingDateMs(row['deleted_at']),
        };
        if (existing.isNotEmpty && _sameValues(existing.single, values)) {
          continue;
        }
        if (existing.isEmpty) {
          await db.insert('payments', values);
        } else {
          await db.update(
            'payments',
            values,
            where: 'id = ?',
            whereArgs: [existing.single['id']],
          );
        }
        if (existing.isNotEmpty &&
            existing.single['bill_id'] != billId &&
            existing.single['bill_id'] != null) {
          await db.insert(
              'receipt_repairs', {'bill_id': existing.single['bill_id']},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        result.changedTables.add('payments');
        result.received++;
      } catch (error) {
        _billingRowFailure(result, 'payments', row['id'], 'pull', error);
      }
    }
  }

  bool _sameValues(Map<String, Object?> local, Map<String, Object?> incoming) =>
      incoming.entries.every((entry) => local[entry.key] == entry.value);

  Future<void> _pullBoxInventory(
      SupabaseClient client, Database db, SyncResult result) async {
    // Some writers supply a device timestamp. Page the snapshot until all writers use a server clock.
    const pageSize = 200;
    for (var offset = 0;; offset += pageSize) {
      final rows = await client
          .from('box_inventory')
          .select()
          .order('id')
          .range(offset, offset + pageSize - 1);
      if (rows.isEmpty) break;
      await db.transaction((txn) async {
        for (final row in rows) {
          final groupId = row['id'] as String;
          final local = await txn.query('box_inventory',
              where: 'remote_id = ?', whereArgs: [groupId], limit: 1);
          if (local.isNotEmpty && local.single['is_dirty'] == 1) continue;
          final parent = await txn.query('bangles',
              columns: ['id'],
              where: 'remote_id = ? AND is_deleted = 0',
              whereArgs: [row['bangle_id']],
              limit: 1);
          if (parent.isEmpty) continue;
          final values = {
            'remote_id': groupId,
            'bangle_id': parent.single['id'],
            'sealed_boxes': row['sealed_boxes'],
            'configured': row['configured'] == true ? 1 : 0,
            'is_bundle': row['is_bundle'] == true ? 1 : 0,
            'recipe_json': jsonEncode(row['recipe'] ?? []),
            'open_boxes_json': jsonEncode(row['open_boxes'] ?? []),
            'updated_at': _ms(row['updated_at']),
            'is_dirty': 0,
            'is_deleted': 0,
          };
          if (local.isEmpty) {
            await txn.insert('box_inventory', {'id': groupId, ...values});
          } else {
            if (_sameValues(local.single, values)) continue;
            await txn.update('box_inventory', values,
                where: 'id = ?', whereArgs: [local.single['id']]);
          }
          result.changedTables.add('box_inventory');
        }
      });
      if (rows.length < pageSize) break;
    }
  }

  // ---------------------------------------------------------------------------
  // FIRST SYNC (existing local data)
  // ---------------------------------------------------------------------------
  Future<void> firstSync(
      {void Function(int done, int total)? onProgress}) async {
    if (_running) return;
    _running = true;
    _idle = Completer<void>();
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
      await push();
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
      _idle!.complete();
    }
  }

  // ---------------------------------------------------------------------------
  // PROFILES and PHOTOS
  // ---------------------------------------------------------------------------
  Future<void> fetchProfiles() async {
    final client = Supabase.instance.client;
    final db = await DbHelper.instance.db;
    final rows = await client.from('profiles').select('id, username');
    if (rows.isEmpty) return;
    final batch = db.batch();
    for (final r in rows) {
      batch.insert('profiles_cache', {'id': r['id'], 'username': r['username']},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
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
  final _photoDownloads = <String, Future<String?>>{};

  Future<String?> downloadPhoto(String remotePath) =>
      _photoDownloads.putIfAbsent(
        remotePath,
        () => _downloadPhoto(remotePath).whenComplete(() {
          _photoDownloads.remove(remotePath);
        }),
      );

  Future<String?> _downloadPhoto(String remotePath) async {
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
    final d = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM box_correction_outbox')) ??
        0;
    return a + b + c + d;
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
