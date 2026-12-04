import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../constants.dart';
import '../models/bangle.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  Database? _db;

  /// DB file name. Tests override this so parallel test files don't contend
  /// for the same SQLite file.
  static String dbName = 'bangles.db';

  Future<Database> get db async {
    _db ??= await openDatabase(
      join(await getDatabasesPath(), dbName),
      version: 3,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE bangles(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            imagePath TEXT, type TEXT NOT NULL DEFAULT 'Others',
            description TEXT, color TEXT,
            size TEXT, unit TEXT, quantity INTEGER, createdAt INTEGER
          )''');
        await _createAdminTable(d);
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        // v2 adds the local admin account table; bangles is untouched.
        if (oldVersion < 2) await _createAdminTable(d);
        if (oldVersion < 3) {
          await d.execute(
            "ALTER TABLE bangles ADD COLUMN type TEXT NOT NULL DEFAULT 'Others'",
          );
        }
      },
    );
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
    final rows = await d.query('bangles', orderBy: 'createdAt DESC');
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

  Future<int> insert(Bangle b) async =>
      (await db).insert('bangles', b.toMap()..remove('id'));

  Future<bool> isEmpty() async {
    final rows = await (await db).query('bangles', columns: ['id'], limit: 1);
    return rows.isEmpty;
  }

  /// Debug-only synthetic stock for profiling list scrolling.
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
      });
    }
    await batch.commit(noResult: true);
  }

  Future<void> update(Bangle b) async => (await db)
      .update('bangles', b.toMap(), where: 'id = ?', whereArgs: [b.id]);

  Future<void> setQuantity(int id, int qty) async => (await db)
      .update('bangles', {'quantity': qty}, where: 'id = ?', whereArgs: [id]);

  /// Undo for a sale: puts back the quantity captured before selling.
  Future<void> restoreQuantity(int id, int qty) => setQuantity(id, qty);

  /// Undo for a delete: re-inserts the row with its original id and image path.
  Future<void> restore(Bangle b) async => (await db).insert(
        'bangles',
        b.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> delete(int id) async =>
      (await db).delete('bangles', where: 'id = ?', whereArgs: [id]);
}
