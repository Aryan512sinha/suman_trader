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
      version: 10,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE bangles(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            imagePath TEXT, type TEXT NOT NULL DEFAULT 'Others',
            description TEXT, color TEXT,
            size TEXT, unit TEXT, quantity INTEGER, createdAt INTEGER,
            added_by TEXT DEFAULT 'staff', created_at INTEGER,
            remote_id TEXT UNIQUE, updated_at INTEGER, is_dirty INTEGER DEFAULT 1,
            is_deleted INTEGER DEFAULT 0, image_remote_path TEXT, last_server_quantity INTEGER,
            image_embedding TEXT
          )''');
        await _createAdminTable(d);
        await d.execute(
            '''CREATE TABLE IF NOT EXISTS sync_state(table_name TEXT PRIMARY KEY, last_synced_at INTEGER)''');
        await d.execute(
            '''CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, remote_id TEXT, delta INTEGER, created_at INTEGER, attempts INTEGER DEFAULT 0)''');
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
        if (oldVersion < 10) {
          await d.execute(
              '''CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, remote_id TEXT, delta INTEGER, created_at INTEGER, attempts INTEGER DEFAULT 0)''');
        }
      },
    );
     await _db!.execute(
         '''CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, remote_id TEXT, delta INTEGER, created_at INTEGER, attempts INTEGER DEFAULT 0)''');
     return _db!;
  }

  static Future<void> _createAdminTable(Database d) => d.execute('''
    CREATE TABLE IF NOT EXISTS admin_account(
      id INTEGER PRIMARY KEY CHECK (id = 1),
      username TEXT NOT NULL,
      passwordHash TEXT NOT NULL,
      salt TEXT NOT NULL,
      recoveryHash TEXT NOT NULL,
      recoverySalt TEXT NOT NULL
    )''');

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
    map['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    map['is_dirty'] = 1;
    await d.update('bangles', map, where: 'id = ?', whereArgs: [b.id]);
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

  Future<void> setQuantity(int id, int qty) async {
    final d = await db;
    await d.update(
        'bangles',
        {
          'quantity': qty,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<void> sell(int id, String remoteId, int delta) async {
    final d = await db;
    await d.transaction((txn) async {
      final rows = await txn.query('bangles',
          columns: ['quantity'], where: 'id = ?', whereArgs: [id]);
      final current = rows.isEmpty ? 0 : rows.first['quantity'] as int;
      await txn.update(
          'bangles',
          {
            'quantity': current + delta,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
            'is_dirty': 1,
          },
          where: 'id = ?',
          whereArgs: [id]);
      await txn.insert('outbox', {
        'remote_id': remoteId,
        'delta': delta,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'attempts': 0,
      });
    });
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
    await d.insert('outbox', {
      'remote_id': remoteId,
      'delta': delta,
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
      batch.insert('bangles', <String, Object?>{
        'imagePath': '',
        'description': 'Dummy item ${i + 1}',
        'color': kColors[i % kColors.length],
        'size': kSizes[i % kSizes.length],
        'unit': kUnits[i % kUnits.length],
        'quantity': i % 17,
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
