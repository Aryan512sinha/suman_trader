import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'db_helper.dart';
import '../models/shop_profile.dart';
import '../services/phone_number.dart';

class BillingRepository {
  static const _receivedAmount = '''
    COALESCE((SELECT SUM(p.amount) FROM payments p
      WHERE p.bill_id = b.id AND p.deleted_at IS NULL), 0) AS received_amount
  ''';

  Map<String, Object?> _withBalance(Map<String, Object?> row) {
    final received = ((row['customer_type'] == 'retail'
            ? row['paid_amount']
            : row['received_amount']) as num)
        .toDouble();
    final total = (row['total'] as num).toDouble();
    return {
      ...row,
      'paid_amount': received,
      'due_amount':
          ((total - received) * 100).round().clamp(0, double.infinity) / 100,
    };
  }

  bool _shopProfileTableReady = false;

  Future<void> _ensureShopProfileTable() async {
    if (_shopProfileTableReady) return;
    final db = await DbHelper.instance.db;
    await db.transaction((txn) async {
      await txn.execute('''
        CREATE TABLE IF NOT EXISTS shop_profile(
          id INTEGER PRIMARY KEY CHECK (id = 1),
          shop_name TEXT NOT NULL,
          address TEXT,
          phone TEXT,
          gst_no TEXT,
          footer_note TEXT,
          updated_at INTEGER NOT NULL
        )
      ''');
      final columns = await txn.rawQuery('PRAGMA table_info(shop_profile)');
      if (!columns.any((column) => column['name'] == 'email')) {
        await txn.execute('ALTER TABLE shop_profile ADD COLUMN email TEXT');
      }
    });
    _shopProfileTableReady = true;
  }

  Future<ShopProfile?> getCachedShopProfile() async {
    await _ensureShopProfileTable();
    final row = await _getLocalShopProfileRow();
    return row == null ? null : _profileFromRow(row);
  }

  Future<ShopProfile?> getShopProfile() async {
    await _ensureShopProfileTable();
    final localRow = await _getLocalShopProfileRow();
    final localProfile = localRow == null ? null : _profileFromRow(localRow);
    final client = _authenticatedClient;
    if (client == null) return localProfile;

    try {
      final row =
          await client.from('shop_profile').select().eq('id', 1).maybeSingle();
      if (row == null) {
        if (localProfile != null) {
          await _upsertCloudProfile(client, localProfile);
        }
        return localProfile;
      }

      final cloudUpdatedAt = _timestampMillis(row['updated_at']);
      final localUpdatedAt = _timestampMillis(localRow?['updated_at']);
      if (localProfile != null && localUpdatedAt > cloudUpdatedAt) {
        await _upsertCloudProfile(client, localProfile);
        return localProfile;
      }

      final cloudProfile = _profileFromRow(row);
      await _saveLocalShopProfile(cloudProfile, updatedAt: cloudUpdatedAt);
      return cloudProfile;
    } catch (error) {
      debugPrint(
        '[billing] Cloud shop-profile read failed; using local profile: $error',
      );
      return localProfile;
    }
  }

  Future<Map<String, Object?>?> _getLocalShopProfileRow() async {
    final rows = await (await DbHelper.instance.db).query(
      'shop_profile',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.single;
  }

  ShopProfile _profileFromRow(Map<String, Object?> row) {
    return ShopProfile(
      shopName: row['shop_name'] as String,
      address: row['address'] as String?,
      phone: row['phone'] as String?,
      gstNo: row['gst_no'] as String?,
      email: row['email'] as String?,
      footerNote: row['footer_note'] as String?,
    );
  }

  Future<void> saveShopProfile(ShopProfile profile) async {
    checkOptionalPhone(_optionalText(profile.phone));
    await _ensureShopProfileTable();
    await _saveLocalShopProfile(profile);
    final client = _authenticatedClient;
    if (client == null) return;

    try {
      await _upsertCloudProfile(client, profile);
    } catch (error) {
      debugPrint('[billing] Cloud shop-profile save failed: $error');
      throw ShopProfileSyncException(error.toString());
    }
  }

  Future<void> _upsertCloudProfile(
    SupabaseClient client,
    ShopProfile profile,
  ) async {
    await client.from('shop_profile').upsert(
      {
        'id': 1,
        'shop_name': profile.shopName.trim(),
        'address': _optionalText(profile.address),
        'phone': _optionalText(profile.phone),
        'gst_no': _optionalText(profile.gstNo),
        'email': _optionalText(profile.email),
        'footer_note': _optionalText(profile.footerNote),
      },
      onConflict: 'id',
    );
  }

  Future<void> _saveLocalShopProfile(
    ShopProfile profile, {
    int? updatedAt,
  }) async {
    await (await DbHelper.instance.db).insert(
      'shop_profile',
      {
        'id': 1,
        'shop_name': profile.shopName.trim(),
        'address': _optionalText(profile.address),
        'phone': _optionalText(profile.phone),
        'gst_no': _optionalText(profile.gstNo),
        'email': _optionalText(profile.email),
        'footer_note': _optionalText(profile.footerNote),
        'updated_at': updatedAt ?? DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  SupabaseClient? get _authenticatedClient {
    try {
      final client = Supabase.instance.client;
      return client.auth.currentUser == null ? null : client;
    } on AssertionError {
      return null;
    }
  }

  Future<Map<String, Object?>?> getBill(int billId) async {
    await _ensureShopProfileTable();
    final rows = await (await DbHelper.instance.db).rawQuery(
      '''
      SELECT b.*, c.firm_name, c.gst_no, c.phone, c.address, $_receivedAmount
      FROM local_bills b
      LEFT JOIN bill_customers c ON c.id = b.customer_id
      WHERE b.id = ? AND b.deleted_at IS NULL
      ''',
      [billId],
    );
    if (rows.isEmpty) return null;
    return _withBalance(rows.single);
  }

  Future<List<Map<String, Object?>>> getBillItems(int billId) async {
    await _ensureShopProfileTable();
    return (await DbHelper.instance.db).rawQuery(
      '''
      SELECT i.*, g.type, g.imagePath AS image_path
      FROM local_bill_items i
      LEFT JOIN bangles g ON g.id = i.bangle_id
      WHERE i.bill_id = ? AND i.deleted_at IS NULL
      ORDER BY i.id
      ''',
      [billId],
    );
  }

  Future<List<Map<String, Object?>>> getRecentBills(
      {int limit = 50, int? wholesalerId}) async {
    await _ensureShopProfileTable();
    final rows = await (await DbHelper.instance.db).rawQuery(
      '''
      SELECT b.*, $_receivedAmount
      FROM local_bills b
      WHERE b.deleted_at IS NULL
        ${wholesalerId == null ? '' : 'AND b.wholesaler_id = ?'}
      ORDER BY b.created_at DESC
      LIMIT ?
      ''',
      [if (wholesalerId != null) wholesalerId, limit],
    );
    return rows.map(_withBalance).toList();
  }

  Future<void> deleteBill(int billId) => DbHelper.instance.deleteBill(billId);

  String? _optionalText(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  int _timestampMillis(Object? value) {
    if (value is num) return value.toInt();
    final asInt = int.tryParse('$value');
    if (asInt != null) return asInt;
    return DateTime.tryParse('$value')?.millisecondsSinceEpoch ?? 0;
  }
}

class ShopProfileSyncException implements Exception {
  const ShopProfileSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}
