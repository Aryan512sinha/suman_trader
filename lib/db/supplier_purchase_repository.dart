import 'dart:convert';

import 'db_helper.dart';
import '../services/phone_number.dart';

class SupplierPurchaseRepository {
  const SupplierPurchaseRepository();

  static String supplierKey(Map<String, Object?> row) {
    if (row['supplier_key'] case final String key) return key;
    final contact = [
      for (final column in ['firm_name', 'location', 'phone'])
        (row[column] as String? ?? '').trim().toLowerCase(),
    ];
    if (contact[1].isEmpty && contact[2].isEmpty) {
      return 'legacy:${row['remote_id'] ?? row['id']}';
    }
    return jsonEncode(contact);
  }

  Future<List<Map<String, Object?>>> getPurchases() async {
    final db = await DbHelper.instance.db;
    return db.rawQuery('''
      SELECT p.*,
        COALESCE(SUM(CASE WHEN pay.deleted_at IS NULL THEN pay.amount ELSE 0 END), 0) AS paid_amount,
        MAX(0, p.total_amount - COALESCE(SUM(
          CASE WHEN pay.deleted_at IS NULL THEN pay.amount ELSE 0 END
        ), 0)) AS due_amount
      FROM supplier_purchases p
      LEFT JOIN supplier_purchase_payments pay
        ON pay.supplier_purchase_id = p.id
      WHERE p.deleted_at IS NULL
      GROUP BY p.id
      ORDER BY p.created_at DESC, p.id DESC
    ''');
  }

  Future<int> addPurchase({
    required String firmName,
    String? location,
    String? phone,
    required String bangleDescription,
    required int quantity,
    required double totalAmount,
    required double initiallyPaid,
    required String paymentMode,
    int? deliveredAt,
    String? existingSupplierKey,
  }) async {
    _validatePurchase(
      firmName: firmName,
      phone: phone,
      bangleDescription: bangleDescription,
      quantity: quantity,
      totalAmount: totalAmount,
      initiallyPaid: initiallyPaid,
      paymentMode: paymentMode,
    );

    final db = await DbHelper.instance.db;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final contacts = <String, Object?>{
        'firm_name': firmName.trim(),
        'location': _optionalText(location),
        'phone': _optionalText(phone),
      };
      final key = existingSupplierKey ??
          (await txn.rawQuery('SELECT lower(hex(randomblob(16))) AS id'))
              .single['id'] as String;
      if (existingSupplierKey != null) {
        final rows = await txn.query('supplier_purchases',
            where:
                'deleted_at IS NULL AND (supplier_key IS NULL OR supplier_key = ?)',
            whereArgs: [key]);
        for (final row in rows.where((row) => supplierKey(row) == key)) {
          if (row['supplier_key'] == key &&
              contacts.entries
                  .every((entry) => row[entry.key] == entry.value)) {
            continue;
          }
          await txn.update(
              'supplier_purchases',
              {
                ...contacts,
                'supplier_key': key,
                'updated_at': now,
                'is_dirty': 1,
              },
              where: 'id = ?',
              whereArgs: [row['id']]);
        }
      }
      final purchaseId = await txn.insert('supplier_purchases', {
        ...contacts,
        'supplier_key': key,
        'bangle_description': bangleDescription.trim(),
        'quantity': quantity,
        'total_amount': totalAmount,
        'delivered_at': deliveredAt,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
      if (initiallyPaid > 0) {
        await txn.insert('supplier_purchase_payments', {
          'supplier_purchase_id': purchaseId,
          'amount': initiallyPaid,
          'mode': paymentMode,
          'paid_on': now,
          'note': 'Initial payment',
          'created_at': now,
          'updated_at': now,
          'is_dirty': 1,
        });
      }
      return purchaseId;
    });
  }

  Future<int> recordPayment({
    required int purchaseId,
    required double amount,
    required String mode,
    required int paidOn,
    String? note,
  }) async {
    _validateMoney(amount, allowZero: false);
    if (mode != 'cash' && mode != 'online') {
      throw ArgumentError.value(mode, 'mode', 'Must be cash or online.');
    }

    final db = await DbHelper.instance.db;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final purchases = await txn.query(
        'supplier_purchases',
        columns: ['total_amount'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [purchaseId],
        limit: 1,
      );
      if (purchases.isEmpty) throw StateError('Purchase no longer exists.');
      final paidRows = await txn.rawQuery('''
        SELECT COALESCE(SUM(amount), 0) AS paid
        FROM supplier_purchase_payments
        WHERE supplier_purchase_id = ? AND deleted_at IS NULL
      ''', [purchaseId]);
      final total = (purchases.single['total_amount'] as num).toDouble();
      final paid = (paidRows.single['paid'] as num).toDouble();
      if (_cents(amount) > _cents(total - paid)) {
        throw ArgumentError.value(amount, 'amount', 'Payment exceeds the due.');
      }
      return txn.insert('supplier_purchase_payments', {
        'supplier_purchase_id': purchaseId,
        'amount': amount,
        'mode': mode,
        'paid_on': paidOn,
        'note': _optionalText(note),
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
    });
  }

  Future<void> setDeliveredAt({
    required int purchaseId,
    required int? deliveredAt,
  }) async {
    final db = await DbHelper.instance.db;
    final changed = await db.update(
      'supplier_purchases',
      {
        'delivered_at': deliveredAt,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
        'is_dirty': 1,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [purchaseId],
    );
    if (changed == 0) throw StateError('Purchase no longer exists.');
  }

  Future<List<Map<String, Object?>>> getPaymentHistory(int purchaseId) async {
    final db = await DbHelper.instance.db;
    return db.query(
      'supplier_purchase_payments',
      where: 'supplier_purchase_id = ? AND deleted_at IS NULL',
      whereArgs: [purchaseId],
      orderBy: 'paid_on DESC, id DESC',
    );
  }

  static void _validatePurchase({
    required String firmName,
    required String? phone,
    required String bangleDescription,
    required int quantity,
    required double totalAmount,
    required double initiallyPaid,
    required String paymentMode,
  }) {
    if (firmName.trim().isEmpty) {
      throw ArgumentError('Firm name is required.');
    }
    if (bangleDescription.trim().isEmpty) {
      throw ArgumentError('Bangle description is required.');
    }
    if (quantity < 1) throw ArgumentError.value(quantity, 'quantity');
    checkOptionalPhone(phone?.trim());
    _validateMoney(totalAmount, allowZero: false);
    _validateMoney(initiallyPaid);
    if (_cents(initiallyPaid) > _cents(totalAmount)) {
      throw ArgumentError.value(initiallyPaid, 'initiallyPaid',
          'Payment cannot exceed the purchase total.');
    }
    if (paymentMode != 'cash' && paymentMode != 'online') {
      throw ArgumentError.value(
          paymentMode, 'paymentMode', 'Must be cash or online.');
    }
  }

  static void _validateMoney(double value, {bool allowZero = true}) {
    if (!value.isFinite ||
        value < 0 ||
        (!allowZero && value == 0) ||
        (value * 100 - (value * 100).round()).abs() > 0.000001) {
      throw ArgumentError.value(
          value, 'amount', 'Use a valid amount with up to 2 decimal places.');
    }
  }

  static int _cents(double value) => (value * 100).round();

  static String? _optionalText(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
