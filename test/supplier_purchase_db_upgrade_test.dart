import 'package:bangle_stock/db/db_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'supplier_purchase_db_upgrade_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
    final oldDb = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 24,
        onCreate: (db, version) async {
          await db.execute(
              'CREATE TABLE legacy_data(id INTEGER PRIMARY KEY, value TEXT)');
          await db.insert('legacy_data', {'id': 1, 'value': 'preserved'});
        },
      ),
    );
    await oldDb.close();
  });

  test('upgrades v24 with purchase ledger tables and keeps existing data',
      () async {
    final db = await DbHelper.instance.db;
    expect(await db.getVersion(), 27);
    expect(await db.query('legacy_data'), [
      {'id': 1, 'value': 'preserved'}
    ]);
    expect(
      (await db.rawQuery('PRAGMA table_info(supplier_purchases)'))
          .map((column) => column['name']),
      containsAll(
          ['firm_name', 'bangle_description', 'quantity', 'delivered_at']),
    );
    expect(
      (await db.rawQuery('PRAGMA table_info(supplier_purchase_payments)'))
          .map((column) => column['name']),
      containsAll(['supplier_purchase_id', 'amount', 'mode', 'paid_on']),
    );
  });
}
