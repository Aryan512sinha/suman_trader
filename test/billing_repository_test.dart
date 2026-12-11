import 'package:bangle_stock/db/billing_repository.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/models/shop_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'billing_repository_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
  });

  test('existing shop profile table is upgraded to save email', () async {
    final db = await DbHelper.instance.db;
    await db.execute('''
      CREATE TABLE shop_profile(
        id INTEGER PRIMARY KEY CHECK (id = 1),
        shop_name TEXT NOT NULL,
        address TEXT,
        phone TEXT,
        gst_no TEXT,
        footer_note TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');

    final repository = BillingRepository();
    const profile = ShopProfile(
      shopName: 'SUMAN TRADERS',
      email: 'sumantrader12@gmail.com',
    );
    await repository.saveShopProfile(profile);

    expect((await repository.getShopProfile())?.email, profile.email);
  });
}
