import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/bangle.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  Database? _db;

  Future<Database> get db async {
    _db ??= await openDatabase(
      join(await getDatabasesPath(), 'bangles.db'),
      version: 1,
      onCreate: (d, v) => d.execute('''
        CREATE TABLE bangles(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          imagePath TEXT, description TEXT, color TEXT,
          size TEXT, unit TEXT, quantity INTEGER, createdAt INTEGER
        )'''),
    );
    return _db!;
  }

  Future<List<Bangle>> getAll() async {
    final d = await db;
    final rows = await d.query('bangles', orderBy: 'createdAt DESC');
    return rows.map(Bangle.fromMap).toList();
  }

  Future<void> insert(Bangle b) async =>
      (await db).insert('bangles', b.toMap()..remove('id'));

  Future<void> update(Bangle b) async =>
      (await db).update('bangles', b.toMap(), where: 'id = ?', whereArgs: [b.id]);

  Future<void> setQuantity(int id, int qty) async => (await db)
      .update('bangles', {'quantity': qty}, where: 'id = ?', whereArgs: [id]);

  Future<void> delete(int id) async =>
      (await db).delete('bangles', where: 'id = ?', whereArgs: [id]);
}
