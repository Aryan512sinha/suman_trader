import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../constants.dart';
import '../models/bangle.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  Database? _db;

  static String dbName = 'bangles.db';

  Future<Database> get db async {
    _db ??= await openDatabase(
      join(await getDatabasesPath(), dbName),
      version: 12,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE bangles(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            imagePath TEXT, type TEXT NOT NULL DEFAULT 'Others',
            description TEXT, color TEXT,
            size TEXT, unit TEXT, quantity INTEGER,
            sets INTEGER NOT NULL DEFAULT 0, boxes INTEGER NOT NULL DEFAULT 0,
            createdAt INTEGER,
            added_by TEXT DEFAULT 'staff', created_at INTEGER,
            remote_id TEXT UNIQUE, updated_at INTEGER, is_dirty INTEGER DEFAULT 1,
            is_deleted INTEGER DEFAULT 0, image_remote_path TEXT, last_server_quantity INTEGER,
            image_embedding TEXT
          )''');
        await _createAdminTable(d);
        await d.execute(
            '''CREATE TABLE IF NOT EXISTS sync_state(table_name TEXT PRIMARY KEY, last_synced_at INTEGER)''');
        await d.execute(
            '''CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, remote_id TEXT, delta INTEGER, delta_sets INTEGER NOT NULL DEFAULT 0, delta_boxes INTEGER NOT NULL DEFAULT 0, created_at INTEGER, attempts INTEGER DEFAULT 0)''');
        await _createBillingTables(d);
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createAdminTable(d);
        if (oldVersion < 3) {
          await d.execute(
              "ALTER TABLE bangles ADD COLUMN type TEXT NOT NULL DEFAULT 'Others'");
        }
        if (oldVersion < 4) {
          await d.execute(
              "ALTER TABLE bangles ADD COLUMN added_by TEXT DEFAULT 'staff'");
          await d.execute("ALTER TABLE bangles ADD COLUMN created_at INTEGER");
          final now = DateTime.now().millisecondsSinceEpoch;
          await d.execute(
              "UPDATE bangles SET added_by = 'staff' WHERE added_by IS NULL");
          await d.execute(
              "UPDATE bangles SET created_at = $now WHERE created_at IS NULL");
        }
        if (oldVersion < 6) {
          await d.execute("ALTER TABLE bangles ADD COLUMN remote_id TEXT");
          await d.execute("ALTER TABLE bangles ADD COLUMN updated_at INTEGER");
          await d.execute(
              "ALTER TABLE bangles ADD COLUMN is_dirty INTEGER DEFAULT 1");
          await d.execute(
              "ALTER TABLE bangles ADD COLUMN is_deleted INTEGER DEFAULT 0");
          await d
              .execute("ALTER TABLE bangles ADD COLUMN image_remote_path TEXT");
          await d.execute(
              '''CREATE TABLE IF NOT EXISTS sync_state(table_name TEXT PRIMARY KEY, last_synced_at INTEGER)''');
          await d.execute(
              '''CREATE TABLE IF NOT EXISTS profiles_cache(id TEXT PRIMARY KEY, username TEXT)''');
        }
        if (oldVersion < 8) {
          await d.execute(
              '''CREATE TABLE IF NOT EXISTS profiles_cache(id TEXT PRIMARY KEY, username TEXT)''');
        }
        if (oldVersion < 9) {
          await d
              .execute('ALTER TABLE bangles ADD COLUMN image_embedding TEXT');
        }
        if (oldVersion < 10) await _createBillingTables(d);
        if (oldVersion < 11) {
          await d.execute(
              'ALTER TABLE bangles ADD COLUMN sets INTEGER NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE bangles ADD COLUMN boxes INTEGER NOT NULL DEFAULT 0');
          await d.execute('''
            UPDATE bangles
            SET sets = CASE WHEN lower(unit) = 'set' THEN COALESCE(quantity, 0) ELSE 0 END,
                boxes = CASE WHEN lower(unit) IN ('packet', 'box') THEN COALESCE(quantity, 0) ELSE 0 END
          ''');
          await d.execute(
              'ALTER TABLE outbox ADD COLUMN delta_sets INTEGER NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE outbox ADD COLUMN delta_boxes INTEGER NOT NULL DEFAULT 0');
          await d.execute('''
            UPDATE outbox
            SET delta_sets = CASE WHEN (
              SELECT lower(unit) FROM bangles WHERE bangles.remote_id = outbox.remote_id
            ) = 'set' THEN delta ELSE 0 END,
                delta_boxes = CASE WHEN (
              SELECT lower(unit) FROM bangles WHERE bangles.remote_id = outbox.remote_id
            ) IN ('packet', 'box') THEN delta ELSE 0 END
          ''');
          if (oldVersion == 10) {
            await d.execute(
                'ALTER TABLE local_bill_items ADD COLUMN sets INTEGER NOT NULL DEFAULT 0');
            await d.execute(
                'ALTER TABLE local_bill_items ADD COLUMN boxes INTEGER NOT NULL DEFAULT 0');
            await d.execute('''
              UPDATE local_bill_items
              SET sets = CASE WHEN lower(unit) = 'set' THEN quantity ELSE 0 END,
                  boxes = CASE WHEN lower(unit) IN ('packet', 'box') THEN quantity ELSE 0 END
            ''');
          }
        }
        if (oldVersion < 12) {
          await d.execute(
              'ALTER TABLE local_bills ADD COLUMN subtotal REAL NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE local_bills ADD COLUMN discount_percent REAL NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE local_bills ADD COLUMN discount_amount REAL NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE local_bills ADD COLUMN paid_amount REAL NOT NULL DEFAULT 0');
          await d.execute(
              'ALTER TABLE local_bills ADD COLUMN due_amount REAL NOT NULL DEFAULT 0');
          await d.execute('''
            UPDATE local_bills
            SET subtotal = total, due_amount = total
          ''');
        }
      },
    );
    return _db!;
  }

  static double _roundCurrency(double value) => (value * 100).round() / 100;

  static Future<void> _createAdminTable(Database d) => d.execute('''
    CREATE TABLE IF NOT EXISTS admin_account(
      id INTEGER PRIMARY KEY CHECK (id = 1),
      username TEXT NOT NULL,
      passwordHash TEXT NOT NULL,
      salt TEXT NOT NULL,
      recoveryHash TEXT NOT NULL,
      recoverySalt TEXT NOT NULL
    )''');

  static Future<void> _createBillingTables(DatabaseExecutor d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS bill_customers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_type TEXT NOT NULL CHECK(customer_type IN ('wholesaler', 'retail')),
        name TEXT NOT NULL COLLATE NOCASE,
        firm_name TEXT,
        gst_no TEXT,
        phone TEXT,
        address TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE(customer_type, name)
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS local_bills(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        customer_id INTEGER NOT NULL,
        customer_type TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        total REAL NOT NULL,
        subtotal REAL NOT NULL DEFAULT 0,
        discount_percent REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        due_amount REAL NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS local_bill_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bill_id INTEGER NOT NULL,
        bangle_id INTEGER NOT NULL,
        description TEXT NOT NULL,
        color TEXT NOT NULL,
        size TEXT NOT NULL,
        unit TEXT NOT NULL,
        sets INTEGER NOT NULL,
        boxes INTEGER NOT NULL,
        quantity INTEGER NOT NULL,
        unit_price REAL NOT NULL,
        line_total REAL NOT NULL
      )''');
  }

  Future<List<Map<String, Object?>>> getBillCustomers(
    String customerType,
  ) async {
    if (customerType != 'wholesaler' && customerType != 'retail') {
      throw ArgumentError.value(customerType, 'customerType');
    }
    return (await db).query(
      'bill_customers',
      where: 'customer_type = ?',
      whereArgs: [customerType],
      orderBy: 'name COLLATE NOCASE',
    );
  }

  Future<int> saveBillCustomer({
    required String customerType,
    required String name,
    String? firmName,
    String? gstNo,
    String? phone,
    String? address,
  }) async {
    final trimmedName = name.trim();
    if ((customerType != 'wholesaler' && customerType != 'retail') ||
        trimmedName.isEmpty) {
      throw ArgumentError('A valid customer type and name are required.');
    }
    final d = await db;
    await d.insert(
      'bill_customers',
      {
        'customer_type': customerType,
        'name': trimmedName,
        'firm_name': _trimOrNull(firmName),
        'gst_no': _trimOrNull(gstNo),
        'phone': _trimOrNull(phone),
        'address': _trimOrNull(address),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    final rows = await d.query(
      'bill_customers',
      columns: ['id'],
      where: 'customer_type = ? AND name = ? COLLATE NOCASE',
      whereArgs: [customerType, trimmedName],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Could not save customer "$trimmedName".');
    }
    return rows.single['id'] as int;
  }

  Future<int> saveBill({
    required int customerId,
    required String customerType,
    required List<Map<String, Object?>> items,
    double discountPercent = 0,
    double paidAmount = 0,
  }) async {
    if (items.isEmpty) throw ArgumentError('A bill needs at least one item.');
    if (customerType != 'wholesaler' && customerType != 'retail') {
      throw ArgumentError.value(customerType, 'customerType');
    }
    if (!discountPercent.isFinite ||
        discountPercent < 0 ||
        discountPercent > 100 ||
        !paidAmount.isFinite ||
        paidAmount < 0) {
      throw ArgumentError('Discount or paid amount is invalid.');
    }
    if (customerType == 'retail' && (discountPercent != 0 || paidAmount != 0)) {
      throw ArgumentError(
          'Retail bills do not accept discount or payment data.');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final d = await db;
    return d.transaction((txn) async {
      final customers = await txn.query(
        'bill_customers',
        columns: ['id', 'name'],
        where: 'id = ? AND customer_type = ?',
        whereArgs: [customerId, customerType],
        limit: 1,
      );
      if (customers.isEmpty) {
        throw StateError('Select a valid customer before creating the bill.');
      }

      final prepared = <Map<String, Object?>>[];
      final stockByBangle = <int, Map<String, Object?>>{};
      final soldByBangle = <int, Map<String, int>>{};
      var total = 0.0;
      for (final item in items) {
        final bangleId = item['bangle_id'];
        final sets = item['sets'];
        final boxes = item['boxes'];
        final unitPrice = item['unit_price'];
        if (bangleId is! int ||
            sets is! int ||
            boxes is! int ||
            sets < 0 ||
            boxes < 0 ||
            sets + boxes < 1 ||
            unitPrice is! num ||
            !unitPrice.isFinite ||
            unitPrice < 0) {
          throw ArgumentError('Bill item quantity or price is invalid.');
        }

        final rows = await txn.query(
          'bangles',
          columns: [
            'description',
            'color',
            'size',
            'sets',
            'boxes',
            'remote_id',
          ],
          where: 'id = ? AND is_deleted = 0',
          whereArgs: [bangleId],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw StateError('A selected bangle no longer exists.');
        }
        final bangle = rows.single;
        final availableSets = bangle['sets'] as int;
        final availableBoxes = bangle['boxes'] as int;
        final previous = soldByBangle[bangleId] ?? {'sets': 0, 'boxes': 0};
        final totalSets = previous['sets']! + sets;
        final totalBoxes = previous['boxes']! + boxes;
        if (totalSets > availableSets || totalBoxes > availableBoxes) {
          throw StateError(
            'Not enough stock for ${bangle['color']}. Available: $availableSets sets and $availableBoxes boxes.',
          );
        }
        soldByBangle[bangleId] = {'sets': totalSets, 'boxes': totalBoxes};
        stockByBangle[bangleId] = {
          'available_sets': availableSets,
          'available_boxes': availableBoxes,
          'color': bangle['color'],
          'remote_id': bangle['remote_id'],
        };
        final lineTotal = (sets + boxes) * unitPrice.toDouble();
        total += lineTotal;
        prepared.add({
          'bangle_id': bangleId,
          'sets': sets,
          'boxes': boxes,
          'unit_price': unitPrice.toDouble(),
          'line_total': lineTotal,
          'description': bangle['description'],
          'color': bangle['color'],
          'size': bangle['size'],
        });
      }

      final appliedDiscountPercent =
          customerType == 'wholesaler' ? discountPercent : 0.0;
      final discountAmount =
          _roundCurrency(total * appliedDiscountPercent / 100);
      final payableTotal = _roundCurrency(total - discountAmount);
      if (paidAmount > payableTotal) {
        throw ArgumentError('Paid amount cannot exceed the bill total.');
      }
      final dueAmount = _roundCurrency(payableTotal - paidAmount);

      final billId = await txn.insert('local_bills', {
        'customer_id': customerId,
        'customer_type': customerType,
        'customer_name': customers.single['name'],
        'total': payableTotal,
        'subtotal': total,
        'discount_percent': appliedDiscountPercent,
        'discount_amount': discountAmount,
        'paid_amount': paidAmount,
        'due_amount': dueAmount,
        'created_at': now,
      });
      for (final item in prepared) {
        await txn.insert('local_bill_items', {
          'bill_id': billId,
          'bangle_id': item['bangle_id'],
          'description': item['description'],
          'color': item['color'],
          'size': item['size'],
          'unit': _unitLabel(
            item['sets'] as int,
            item['boxes'] as int,
          ),
          'sets': item['sets'],
          'boxes': item['boxes'],
          'quantity': (item['sets'] as int) + (item['boxes'] as int),
          'unit_price': item['unit_price'],
          'line_total': item['line_total'],
        });
      }
      for (final entry in soldByBangle.entries) {
        final bangleId = entry.key;
        final soldSets = entry.value['sets']!;
        final soldBoxes = entry.value['boxes']!;
        final stock = stockByBangle[bangleId]!;
        await txn.update(
          'bangles',
          {
            'sets': (stock['available_sets'] as int) - soldSets,
            'boxes': (stock['available_boxes'] as int) - soldBoxes,
            'quantity': (stock['available_sets'] as int) -
                soldSets +
                (stock['available_boxes'] as int) -
                soldBoxes,
            'unit': _unitLabel(
              (stock['available_sets'] as int) - soldSets,
              (stock['available_boxes'] as int) - soldBoxes,
            ),
            'updated_at': now,
            'is_dirty': 1,
          },
          where: 'id = ?',
          whereArgs: [bangleId],
        );
        final remoteId = stock['remote_id'] as String?;
        if (remoteId != null && remoteId.isNotEmpty) {
          await txn.insert('outbox', {
            'remote_id': remoteId,
            'delta': -(soldSets + soldBoxes),
            'delta_sets': -soldSets,
            'delta_boxes': -soldBoxes,
            'created_at': now,
            'attempts': 0,
          });
        }
      }
      return billId;
    });
  }

  static String? _trimOrNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _unitLabel(int sets, int boxes) {
    if (sets > 0 && boxes > 0) return 'Set + Box';
    if (sets > 0) return 'Set';
    return 'Box';
  }

  Future<List<Bangle>> getAll() async {
    final d = await db;
    final rows = await d.query('bangles',
        where: 'is_deleted = 0', orderBy: 'createdAt DESC');
    return rows.map(Bangle.fromMap).toList();
  }

  Future<List<String>> getDistinctColors() => _distinct('color');
  Future<List<String>> getDistinctSizes() => _distinct('size');

  Future<List<String>> _distinct(String column) async {
    final rows = await (await db).query(
      'bangles',
      distinct: true,
      columns: [column],
      orderBy: '$column COLLATE NOCASE',
    );
    return rows
        .map((row) => (row[column] as String?)?.trim() ?? '')
        .where((value) => value.isNotEmpty)
        .toList();
  }

  Future<int> insert(Bangle b) async {
    final d = await db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = b.toMap()..remove('id');
    map['remote_id'] = _uuid();
    map['updated_at'] = now;
    map['is_dirty'] = 1;
    map['is_deleted'] = 0;
    return d.insert('bangles', map);
  }

  Future<void> update(Bangle b) async {
    final d = await db;
    final map = b.toMap();
    final now = DateTime.now().millisecondsSinceEpoch;
    map['updated_at'] = now;
    map['is_dirty'] = 1;
    await d.transaction((txn) async {
      final rows = await txn.query(
        'bangles',
        columns: ['sets', 'boxes', 'remote_id'],
        where: 'id = ?',
        whereArgs: [b.id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Bangle no longer exists.');
      final previous = rows.single;
      await txn.update('bangles', map, where: 'id = ?', whereArgs: [b.id]);
      final remoteId = previous['remote_id'] as String?;
      final deltaSets = b.sets - (previous['sets'] as int);
      final deltaBoxes = b.boxes - (previous['boxes'] as int);
      if (remoteId != null &&
          remoteId.isNotEmpty &&
          (deltaSets != 0 || deltaBoxes != 0)) {
        await _enqueueStockDelta(
          txn,
          remoteId: remoteId,
          setsDelta: deltaSets,
          boxesDelta: deltaBoxes,
          createdAt: now,
        );
      }
    });
  }

  Future<void> updateImageEmbedding(int id, List<double> embedding) async {
    final d = await db;
    await d.update(
      'bangles',
      {
        'image_embedding': jsonEncode(embedding),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
        'is_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> cacheDownloadedImage({
    required int id,
    required String localPath,
    required String remotePath,
  }) async {
    final d = await db;
    await d.update(
      'bangles',
      {
        'imagePath': localPath,
        'image_remote_path': remotePath,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setStock(
    int id, {
    required int sets,
    required int boxes,
  }) async {
    if (sets < 0 || boxes < 0) {
      throw ArgumentError('Stock counts cannot be negative.');
    }
    final d = await db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.transaction((txn) async {
      final rows = await txn.query(
        'bangles',
        columns: ['sets', 'boxes', 'remote_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Bangle no longer exists.');
      final previous = rows.single;
      final deltaSets = sets - (previous['sets'] as int);
      final deltaBoxes = boxes - (previous['boxes'] as int);
      await txn.update(
        'bangles',
        {
          'sets': sets,
          'boxes': boxes,
          'quantity': sets + boxes,
          'unit': _unitLabel(sets, boxes),
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      final remoteId = previous['remote_id'] as String?;
      if (remoteId != null &&
          remoteId.isNotEmpty &&
          (deltaSets != 0 || deltaBoxes != 0)) {
        await _enqueueStockDelta(
          txn,
          remoteId: remoteId,
          setsDelta: deltaSets,
          boxesDelta: deltaBoxes,
          createdAt: now,
        );
      }
    });
  }

  Future<void> sellStock({
    required int id,
    required int sets,
    required int boxes,
  }) async {
    if (sets < 0 || boxes < 0 || sets + boxes < 1) {
      throw ArgumentError('Enter at least one set or box to sell.');
    }
    final d = await db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.transaction((txn) async {
      final rows = await txn.query('bangles',
          columns: ['sets', 'boxes', 'remote_id'],
          where: 'id = ? AND is_deleted = 0',
          whereArgs: [id]);
      if (rows.isEmpty) throw StateError('Bangle no longer exists.');
      final row = rows.first;
      final currentSets = row['sets'] as int;
      final currentBoxes = row['boxes'] as int;
      if (sets > currentSets || boxes > currentBoxes) {
        throw StateError(
          'Only $currentSets sets and $currentBoxes boxes are available.',
        );
      }
      final newSets = currentSets - sets;
      final newBoxes = currentBoxes - boxes;
      await txn.update(
        'bangles',
        {
          'sets': newSets,
          'boxes': newBoxes,
          'quantity': newSets + newBoxes,
          'unit': _unitLabel(newSets, newBoxes),
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      final remoteId = row['remote_id'] as String?;
      if (remoteId != null && remoteId.isNotEmpty) {
        await _enqueueStockDelta(
          txn,
          remoteId: remoteId,
          setsDelta: -sets,
          boxesDelta: -boxes,
          createdAt: now,
        );
      }
    });
  }

  Future<void> _enqueueStockDelta(
    Transaction txn, {
    required String remoteId,
    required int setsDelta,
    required int boxesDelta,
    required int createdAt,
  }) async {
    await txn.insert('outbox', {
      'remote_id': remoteId,
      'delta': setsDelta + boxesDelta,
      'delta_sets': setsDelta,
      'delta_boxes': boxesDelta,
      'created_at': createdAt,
      'attempts': 0,
    });
  }

  Future<void> setQuantity(int id, int qty) async {
    final rows = await (await db).query(
      'bangles',
      columns: ['sets', 'boxes', 'unit'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final currentSets = rows.single['sets'] as int;
    final currentBoxes = rows.single['boxes'] as int;
    final total = currentSets + currentBoxes;
    final oldUnit = (rows.single['unit'] as String?)?.toLowerCase();
    final sets = total == 0
        ? (oldUnit == 'packet' || oldUnit == 'box' ? 0 : qty)
        : ((currentSets * qty) ~/ total);
    final boxes = total == 0
        ? (oldUnit == 'packet' || oldUnit == 'box' ? qty : 0)
        : qty - sets;
    await setStock(id, sets: sets, boxes: boxes);
  }

  Future<void> sell(int id, String remoteId, int delta) async {
    final rows = await (await db).query(
      'bangles',
      columns: ['sets', 'boxes'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Bangle no longer exists.');
    final currentSets = rows.single['sets'] as int;
    final currentBoxes = rows.single['boxes'] as int;
    if (delta <= 0) {
      final boxesToSell = -delta < currentBoxes ? -delta : currentBoxes;
      await sellStock(
        id: id,
        sets: -delta - boxesToSell,
        boxes: boxesToSell,
      );
      return;
    }
    await setStock(id, sets: currentSets + delta, boxes: currentBoxes);
  }

  Future<void> delete(int id) async {
    final d = await db;
    await d.update(
        'bangles',
        {
          'is_deleted': 1,
          'is_dirty': 1,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<void> restoreDeleted(int id) async {
    final d = await db;
    await d.update(
        'bangles',
        {
          'is_deleted': 0,
          'is_dirty': 1,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<String?> getRemoteId(int id) async {
    final rows = await (await db).query('bangles',
        columns: ['remote_id'], where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return rows.first['remote_id'] as String?;
  }

  Future<void> enqueueDelta(String remoteId, int delta) async {
    final d = await db;
    final rows = await d.query(
      'bangles',
      columns: ['unit'],
      where: 'remote_id = ?',
      whereArgs: [remoteId],
      limit: 1,
    );
    final isSet = rows.isNotEmpty &&
        (rows.single['unit'] as String?)?.toLowerCase() == 'set';
    await d.insert('outbox', {
      'remote_id': remoteId,
      'delta': delta,
      'delta_sets': isSet ? delta : 0,
      'delta_boxes': isSet ? 0 : delta,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'attempts': 0,
    });
  }

  Future<bool> isEmpty() async {
    final rows = await (await db).query('bangles', columns: ['id'], limit: 1);
    return rows.isEmpty;
  }

  Future<void> seedDebugItems(int count) async {
    final d = await db;
    final batch = d.batch();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < count; i++) {
      final unit = kUnits[i % kUnits.length];
      final quantity = i % 17;
      batch.insert('bangles', <String, Object?>{
        'imagePath': '',
        'description': 'Dummy item ${i + 1}',
        'color': kColors[i % kColors.length],
        'size': kSizes[i % kSizes.length],
        'unit': unit,
        'quantity': quantity,
        'sets': unit == 'Set' ? quantity : 0,
        'boxes': unit == 'Packet' ? quantity : 0,
        'createdAt': now - i,
        'remote_id': _uuid(),
        'updated_at': now - i,
        'is_dirty': 1,
        'is_deleted': 0,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateQuantity(int id, int qty) async => setQuantity(id, qty);

  Future<void> setQuantityAlias(int id, int qty) async => setQuantity(id, qty);

  Future<void> restore(Bangle b) async => (await db).insert(
        'bangles',
        b.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> restoreQuantity(int id, int qty) => setQuantity(id, qty);

  Future<void> restoreStock(int id, {required int sets, required int boxes}) =>
      setStock(id, sets: sets, boxes: boxes);
}

String _uuid() {
  final r = Random();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int n) => n.toRadixString(16).padLeft(2, '0');
  final b = bytes.map(hex).join();
  return '${b.substring(0, 8)}-${b.substring(8, 12)}-${b.substring(12, 16)}-${b.substring(16, 20)}-${b.substring(20)}';
}
