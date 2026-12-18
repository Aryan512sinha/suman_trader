import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/services/billing_calculations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DbHelper.dbName = 'billing_db_upgrade_test.db';
    final path = p.join(await getDatabasesPath(), DbHelper.dbName);
    await databaseFactory.deleteDatabase(path);
    final oldDb = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 15,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE bill_customers(
              id INTEGER PRIMARY KEY,
              customer_type TEXT NOT NULL,
              name TEXT NOT NULL,
              firm_name TEXT,
              gst_no TEXT,
              phone TEXT,
              address TEXT,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE local_bills(
              id INTEGER PRIMARY KEY,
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
            )
          ''');
          await db.execute('''
            CREATE TABLE local_bill_items(
              id INTEGER PRIMARY KEY,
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
            )
          ''');
          await db.execute('''
            CREATE TABLE wholesalers(
              id INTEGER PRIMARY KEY,
              name TEXT NOT NULL,
              firm_name TEXT,
              gst_no TEXT,
              phone TEXT,
              address TEXT,
              expected_pay_date INTEGER,
              created_at INTEGER NOT NULL,
              updated_at INTEGER,
              is_dirty INTEGER DEFAULT 1,
              deleted_at INTEGER
            )
          ''');
          await db.execute('''
            CREATE TABLE payments(
              id INTEGER PRIMARY KEY,
              remote_id TEXT,
              wholesaler_id INTEGER NOT NULL,
              bill_id INTEGER,
              amount REAL NOT NULL,
              mode TEXT NOT NULL,
              paid_on INTEGER NOT NULL,
              note TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER,
              is_dirty INTEGER DEFAULT 1,
              deleted_at INTEGER
            )
          ''');
          await db.insert('bill_customers', {
            'id': 1,
            'customer_type': 'wholesaler',
            'name': 'Legacy wholesaler',
            'created_at': 10,
          });
          await db.insert('local_bills', {
            'id': 1,
            'customer_id': 1,
            'customer_type': 'wholesaler',
            'customer_name': 'Legacy wholesaler',
            'total': 100,
            'subtotal': 100,
            'due_amount': 100,
            'created_at': 20,
          });
          await db.insert('local_bill_items', {
            'id': 1,
            'bill_id': 1,
            'bangle_id': 1,
            'description': 'Legacy bangle',
            'color': 'Green',
            'size': '2.4',
            'unit': 'Set',
            'sets': 1,
            'boxes': 0,
            'quantity': 1,
            'unit_price': 100,
            'line_total': 100,
          });
          for (final (id, paid) in [(2, 10000), (3, 3000)]) {
            await db.insert('local_bills', {
              'id': id,
              'customer_id': 1,
              'customer_type': 'wholesaler',
              'customer_name': 'Legacy wholesaler',
              'total': 10000,
              'subtotal': 10000,
              'paid_amount': paid,
              'due_amount': 10000 - paid,
              'created_at': DateTime.parse('2026-12-10T11:00:00+05:30')
                  .millisecondsSinceEpoch,
            });
          }
        },
      ),
    );
    await oldDb.close();
  });

  test('upgrades v15 billing schema without losing existing rows', () async {
    final db = await DbHelper.instance.db;
    final bill = (await db.query('local_bills', where: 'id = 1')).single;
    final item = (await db.query('local_bill_items')).single;
    final customer = (await db.query('bill_customers')).single;
    final wholesaler = (await db.query('wholesalers')).single;

    expect(bill['id'], 1);
    expect(bill['is_dirty'], 1);
    expect(bill['wholesaler_id'], wholesaler['id']);
    expect(item['id'], 1);
    expect(item['is_dirty'], 1);
    for (final row in [bill, item, wholesaler]) {
      expect(row['remote_id'], matches(r'^[0-9a-f-]{36}$'));
      expect(row['is_dirty'], 1);
      expect(row['is_deleted'], 0);
    }
    expect(customer['wholesaler_id'], wholesaler['id']);
    expect(wholesaler['name'], 'Legacy wholesaler');
    expect(wholesaler['opening_due'], 0);
    expect(
        (await db.rawQuery('PRAGMA table_info(payments)'))
            .any((column) => column['name'] == 'is_dirty'),
        isTrue);
  });

  test('upgrading from v19 preserves backfilled receipts and tombstones',
      () async {
    final db = await DbHelper.instance.db;
    expect(await db.getVersion(), 27);
    final before = await db.query('payments', orderBy: 'id');
    expect(before.map((row) => row['amount']), [10000, 3000]);
    expect(before.map((row) => row['is_dirty']), [1, 1]);
    final bills =
        await db.query('local_bills', where: 'id IN (2, 3)', orderBy: 'id');
    expect(before.map((row) => row['remote_id']),
        bills.map((row) => row['remote_id']));
    final income = calculateIncomeTotals(
      payments: await DbHelper.instance.getIncomePayments(),
      selected: DateTime(2026, 12, 10),
      period: IncomePeriod.day,
    );
    expect(income.cash, 13000);
    expect(income.online, 0);
    expect(income.total, 13000);

    await db.transaction((txn) => DbHelper.backfillBillReceipts(txn));
    expect(await db.query('payments', orderBy: 'id'), before);
    await db.update('payments', {'deleted_at': before.first['created_at']},
        where: 'id = ?', whereArgs: [before.first['id']]);
    await db.transaction((txn) => DbHelper.backfillBillReceipts(txn));
    expect(
        (await DbHelper.instance.getIncomePayments()).single['amount'], 3000);
    expect(await db.query('payments'), hasLength(2));
  });
}
