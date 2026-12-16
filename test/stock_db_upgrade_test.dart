import 'package:bangle_stock/db/db_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('v10 upgrade preserves existing values and backfills missing columns',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'stock_db_upgrade_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
    final oldDb = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 10,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE bangles(
              id INTEGER PRIMARY KEY, unit TEXT, quantity INTEGER, sets INTEGER,
              remote_id TEXT, createdAt INTEGER, updated_at INTEGER,
              is_deleted INTEGER DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE outbox(
              id INTEGER PRIMARY KEY, remote_id TEXT, delta INTEGER,
              delta_sets INTEGER
            )
          ''');
          await db.execute('''
            CREATE TABLE local_bills(
              id INTEGER PRIMARY KEY, customer_id INTEGER, customer_type TEXT,
              total REAL, subtotal REAL, paid_amount REAL, created_at INTEGER
            )
          ''');
          await db.execute('''
            CREATE TABLE local_bill_items(
              id INTEGER PRIMARY KEY, bill_id INTEGER, unit TEXT,
              quantity INTEGER, sets INTEGER
            )
          ''');
          await db.execute(
            "INSERT INTO bangles(id, unit, quantity, sets, remote_id) "
            "VALUES (1, 'Box', 3, 7, 'stock-1')",
          );
          await db.execute("INSERT INTO outbox VALUES (1, 'stock-1', -2, -4)");
          await db.execute(
            "INSERT INTO local_bills VALUES (1, 1, 'retail', 90, 100, 0, 1)",
          );
          await db.execute(
              "INSERT INTO local_bill_items VALUES (1, 1, 'Box', 2, 5)");
        },
      ),
    );
    await oldDb.close();
    addTearDown(() => databaseFactory.deleteDatabase(path));

    final db = await DbHelper.instance.db;
    addTearDown(db.close);

    expect(await db.getVersion(), 20);
    final stock = (await db.query('bangles')).single;
    expect(stock['sets'], 7);
    expect(stock['boxes'], 3);
    final outbox = (await db.query('outbox')).single;
    expect(outbox['delta_sets'], -4);
    expect(outbox['delta_boxes'], -2);
    final bill = (await db.query('local_bills')).single;
    expect(bill['subtotal'], 100);
    expect(bill['due_amount'], 90);
    final item = (await db.query('local_bill_items')).single;
    expect(item['sets'], 5);
    expect(item['boxes'], 2);
    expect((await db.query('box_inventory')).single['sealed_boxes'], 3);
  });
}
