import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../constants.dart';
import '../models/bangle.dart';
import '../models/box_inventory.dart';
import '../services/billing_calculations.dart';
import '../services/phone_number.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();
  Future<Database>? _opening;

  static String dbName = 'bangles.db';

  Future<Database> get db => _opening ??= _open();

  Future<Database> _open() async {
    try {
      return await _openDatabase();
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Database> _openDatabase() async {
    return openDatabase(
      join(await getDatabasesPath(), dbName),
      version: 27,
      onOpen: (d) async {
        await d.execute(
          'CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, remote_id TEXT, delta INTEGER, delta_sets INTEGER NOT NULL DEFAULT 0, delta_boxes INTEGER NOT NULL DEFAULT 0, created_at INTEGER, attempts INTEGER DEFAULT 0)',
        );
        await d.execute(
          'CREATE TABLE IF NOT EXISTS profiles_cache(id TEXT PRIMARY KEY, username TEXT)',
        );
        await _createBoxCorrectionOutbox(d);
      },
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
        await _createBoxInventoryTables(d);
        await _createBoxSaleOutbox(d);
        await _createBoxCorrectionOutbox(d);
        await _createWholesalersAndPaymentsTables(d);
        await _createSupplierPurchaseTables(d);
        await _createCollectionTables(d);
        await _upgradeBillingSchema(d);
        await _upgradeBillingSync(d);
        await _upgradeLedgerQueries(d);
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
        if (oldVersion < 10) await _createBillingTables(d);
        if (oldVersion < 11) {
          await _addColumnIfMissing(
            d,
            'bangles',
            'sets',
            'INTEGER NOT NULL DEFAULT 0',
            backfill:
                "CASE WHEN lower(unit) = 'set' THEN COALESCE(quantity, 0) ELSE 0 END",
          );
          await _addColumnIfMissing(
            d,
            'bangles',
            'boxes',
            'INTEGER NOT NULL DEFAULT 0',
            backfill:
                "CASE WHEN lower(unit) IN ('packet', 'box') THEN COALESCE(quantity, 0) ELSE 0 END",
          );
          const outboxUnit =
              '(SELECT lower(unit) FROM bangles WHERE bangles.remote_id = outbox.remote_id)';
          await _addColumnIfMissing(
            d,
            'outbox',
            'delta_sets',
            'INTEGER NOT NULL DEFAULT 0',
            backfill: "CASE WHEN $outboxUnit = 'set' THEN delta ELSE 0 END",
          );
          await _addColumnIfMissing(
            d,
            'outbox',
            'delta_boxes',
            'INTEGER NOT NULL DEFAULT 0',
            backfill:
                "CASE WHEN $outboxUnit IN ('packet', 'box') THEN delta ELSE 0 END",
          );
          await _addColumnIfMissing(
            d,
            'local_bill_items',
            'sets',
            'INTEGER NOT NULL DEFAULT 0',
            backfill: "CASE WHEN lower(unit) = 'set' THEN quantity ELSE 0 END",
          );
          await _addColumnIfMissing(
            d,
            'local_bill_items',
            'boxes',
            'INTEGER NOT NULL DEFAULT 0',
            backfill:
                "CASE WHEN lower(unit) IN ('packet', 'box') THEN quantity ELSE 0 END",
          );
        }
        if (oldVersion < 12) {
          await _addColumnIfMissing(
            d,
            'local_bills',
            'subtotal',
            'REAL NOT NULL DEFAULT 0',
            backfill: 'total',
          );
          await _addColumnIfMissing(
            d,
            'local_bills',
            'discount_percent',
            'REAL NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            d,
            'local_bills',
            'discount_amount',
            'REAL NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            d,
            'local_bills',
            'paid_amount',
            'REAL NOT NULL DEFAULT 0',
          );
          await _addColumnIfMissing(
            d,
            'local_bills',
            'due_amount',
            'REAL NOT NULL DEFAULT 0',
            backfill: 'total',
          );
        }
        if (oldVersion < 13) {
          await _createBoxInventoryTables(d);
          await d.execute('''
            INSERT OR IGNORE INTO box_inventory(
              id, bangle_id, sealed_boxes, configured, recipe_json,
              open_boxes_json, updated_at, is_dirty, is_deleted
            )
            SELECT 'legacy:' || id, id, boxes, 0, '[]', '[]',
                   COALESCE(updated_at, createdAt, 0), 1, 0
            FROM bangles
            WHERE boxes > 0 AND is_deleted = 0
          ''');
        }
        if (oldVersion < 14) await _createBoxSaleOutbox(d);
        if (oldVersion < 16) await _upgradeBillingSchema(d);
        if (oldVersion < 17) {
          await _addColumnIfMissing(
            d,
            'payments',
            'is_backfilled',
            'INTEGER NOT NULL DEFAULT 0',
          );
          await backfillBillReceipts(d);
        }
        if (oldVersion < 18) await _upgradeBillingSync(d);
        if (oldVersion < 19) await _ensureOpeningDue(d);
        if (oldVersion < 20) await _upgradeLedgerQueries(d);
        if (oldVersion < 21) {
          await _createBoxSaleOutbox(d);
          await _addColumnIfMissing(d, 'box_sale_outbox', 'bill_id', 'INTEGER');
          await _addColumnIfMissing(
              d, 'local_bill_items', 'box_inventory_id', 'TEXT');
          await _addColumnIfMissing(
              d, 'local_bill_items', 'box_sale_mode', 'TEXT');
          await _addColumnIfMissing(
              d, 'local_bill_items', 'box_sale_color', 'TEXT');
          await _addColumnIfMissing(
              d, 'local_bill_items', 'box_sale_size', 'TEXT');
          await _addColumnIfMissing(
              d, 'local_bill_items', 'box_sale_quantity', 'INTEGER');
        }
        if (oldVersion < 22) await _createBoxCorrectionOutbox(d);
        if (oldVersion < 24) {
          await _addColumnIfMissing(d, 'local_bills', 'transportation_charge',
              'REAL NOT NULL DEFAULT 0');
          await _addColumnIfMissing(
              d, 'local_bills', 'packing_charge', 'REAL NOT NULL DEFAULT 0');
        }
        if (oldVersion < 23) {
          await _createBoxInventoryTables(d);
          await _addColumnIfMissing(
              d, 'box_inventory', 'is_bundle', 'INTEGER NOT NULL DEFAULT 0');
        }
        if (oldVersion < 25) await _createSupplierPurchaseTables(d);
        if (oldVersion < 26) await _createCollectionTables(d);
        if (oldVersion < 27) {
          await _addColumnIfMissing(d, 'supplier_purchases', 'supplier_key', 'TEXT');
        }
      },
    );
  }

  static Future<void> _upgradeLedgerQueries(Database d) async {
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_payments_period ON payments(paid_on) WHERE deleted_at IS NULL');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_payments_bill ON payments(bill_id)');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_payments_wholesaler ON payments(wholesaler_id) WHERE deleted_at IS NULL');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_bills_wholesaler ON local_bills(wholesaler_id) WHERE deleted_at IS NULL');
    await d.execute(
        'CREATE TABLE IF NOT EXISTS receipt_repairs(bill_id INTEGER PRIMARY KEY)');
    await d.execute(
        '''INSERT OR IGNORE INTO receipt_repairs SELECT b.id FROM local_bills b
      WHERE b.deleted_at IS NULL AND b.paid_amount > 0 AND b.wholesaler_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM payments p WHERE p.bill_id = b.id)''');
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
        wholesaler_id INTEGER,
        created_at INTEGER NOT NULL,
        UNIQUE(customer_type, name)
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS local_bills(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
        customer_id INTEGER NOT NULL,
        customer_type TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        wholesaler_id INTEGER,
        total REAL NOT NULL,
        subtotal REAL NOT NULL DEFAULT 0,
        discount_percent REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        transportation_charge REAL NOT NULL DEFAULT 0,
        packing_charge REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        due_amount REAL NOT NULL DEFAULT 0,
        payment_mode TEXT,
        will_pay_on INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        is_dirty INTEGER DEFAULT 1,
        deleted_at INTEGER
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS local_bill_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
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
        line_total REAL NOT NULL,
        box_inventory_id TEXT,
        box_sale_mode TEXT,
        box_sale_color TEXT,
        box_sale_size TEXT,
        box_sale_quantity INTEGER,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER,
        is_dirty INTEGER DEFAULT 1,
        deleted_at INTEGER
      )''');
  }

  static Future<void> _createWholesalersAndPaymentsTables(
      DatabaseExecutor d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS wholesalers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
        name TEXT NOT NULL,
        firm_name TEXT,
        gst_no TEXT,
        phone TEXT,
        address TEXT,
        expected_pay_date INTEGER,
        opening_due REAL NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        is_dirty INTEGER DEFAULT 1,
        deleted_at INTEGER
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
        wholesaler_id INTEGER NOT NULL,
        bill_id INTEGER,
        amount REAL NOT NULL,
        mode TEXT NOT NULL CHECK(mode IN ('cash', 'online')),
        is_backfilled INTEGER NOT NULL DEFAULT 0,
        paid_on INTEGER NOT NULL,
        note TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        is_dirty INTEGER DEFAULT 1,
        deleted_at INTEGER
      )''');
  }

  static Future<void> _createCollectionTables(DatabaseExecutor d) async {
    await _createWholesalersAndPaymentsTables(d);
    await d.execute('''
      CREATE TABLE IF NOT EXISTS wholesaler_reminders(
        wholesaler_id INTEGER PRIMARY KEY,
        due_alerts INTEGER NOT NULL DEFAULT 0,
        collection_alerts INTEGER NOT NULL DEFAULT 0
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS wholesaler_collections(
        wholesaler_id INTEGER NOT NULL,
        scheduled_at INTEGER NOT NULL,
        snoozed_until INTEGER,
        PRIMARY KEY (wholesaler_id, scheduled_at)
      )''');
    await _addColumnIfMissing(d, 'payments', 'collection_at', 'INTEGER');
    await _addColumnIfMissing(d, 'wholesalers', 'collection_schedule', 'TEXT');
  }

  static Future<void> _createSupplierPurchaseTables(DatabaseExecutor d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS supplier_purchases(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
        firm_name TEXT NOT NULL,
        supplier_key TEXT,
        location TEXT,
        phone TEXT,
        bangle_description TEXT NOT NULL,
        quantity INTEGER NOT NULL CHECK(quantity > 0),
        total_amount REAL NOT NULL CHECK(total_amount > 0),
        delivered_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        deleted_at INTEGER
      )''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS supplier_purchase_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        remote_id TEXT UNIQUE,
        supplier_purchase_id INTEGER NOT NULL,
        amount REAL NOT NULL CHECK(amount > 0),
        mode TEXT NOT NULL CHECK(mode IN ('cash', 'online')),
        paid_on INTEGER NOT NULL,
        note TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        deleted_at INTEGER
      )''');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_supplier_purchases_updated ON supplier_purchases(updated_at)');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_supplier_purchase_payments_parent ON supplier_purchase_payments(supplier_purchase_id)');
    await d.execute(
        'CREATE INDEX IF NOT EXISTS idx_supplier_purchase_payments_updated ON supplier_purchase_payments(updated_at)');
  }

  static Future<void> _upgradeBillingSchema(DatabaseExecutor d) async {
    await _createBillingTables(d);
    await _createWholesalersAndPaymentsTables(d);
    await _ensureOpeningDue(d);

    await _addColumnIfMissing(d, 'bill_customers', 'wholesaler_id', 'INTEGER');
    await _addColumnIfMissing(d, 'local_bills', 'remote_id', 'TEXT');
    await _addColumnIfMissing(d, 'local_bills', 'wholesaler_id', 'INTEGER');
    await _addColumnIfMissing(d, 'local_bills', 'updated_at', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'local_bills',
      'is_dirty',
      'INTEGER NOT NULL DEFAULT 1',
    );
    await _addColumnIfMissing(d, 'local_bills', 'deleted_at', 'INTEGER');
    await _addColumnIfMissing(d, 'local_bills', 'payment_mode', 'TEXT');
    await _addColumnIfMissing(d, 'local_bills', 'will_pay_on', 'INTEGER');
    await _addColumnIfMissing(d, 'local_bill_items', 'remote_id', 'TEXT');
    await _addColumnIfMissing(d, 'local_bill_items', 'created_at', 'INTEGER');
    await _addColumnIfMissing(d, 'local_bill_items', 'updated_at', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'local_bill_items',
      'is_dirty',
      'INTEGER NOT NULL DEFAULT 1',
    );
    await _addColumnIfMissing(d, 'local_bill_items', 'deleted_at', 'INTEGER');

    await _addColumnIfMissing(d, 'wholesalers', 'remote_id', 'TEXT');
    await _addColumnIfMissing(d, 'wholesalers', 'firm_name', 'TEXT');
    await _addColumnIfMissing(d, 'wholesalers', 'gst_no', 'TEXT');
    await _addColumnIfMissing(d, 'wholesalers', 'phone', 'TEXT');
    await _addColumnIfMissing(d, 'wholesalers', 'address', 'TEXT');
    await _addColumnIfMissing(d, 'wholesalers', 'expected_pay_date', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'wholesalers',
      'created_at',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(d, 'wholesalers', 'updated_at', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'wholesalers',
      'is_dirty',
      'INTEGER NOT NULL DEFAULT 1',
    );
    await _addColumnIfMissing(d, 'wholesalers', 'deleted_at', 'INTEGER');

    await _addColumnIfMissing(d, 'payments', 'remote_id', 'TEXT');
    await _addColumnIfMissing(d, 'payments', 'wholesaler_id', 'INTEGER');
    await _addColumnIfMissing(d, 'payments', 'bill_id', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'payments',
      'amount',
      'REAL NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      d,
      'payments',
      'mode',
      "TEXT NOT NULL DEFAULT 'cash'",
    );
    await _addColumnIfMissing(
      d,
      'payments',
      'paid_on',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(d, 'payments', 'note', 'TEXT');
    await _addColumnIfMissing(
      d,
      'payments',
      'created_at',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(d, 'payments', 'updated_at', 'INTEGER');
    await _addColumnIfMissing(
      d,
      'payments',
      'is_dirty',
      'INTEGER NOT NULL DEFAULT 1',
    );
    await _addColumnIfMissing(d, 'payments', 'deleted_at', 'INTEGER');

    await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_local_bills_remote_id ON local_bills(remote_id)',
    );
    await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_local_bill_items_remote_id ON local_bill_items(remote_id)',
    );
    await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_wholesalers_remote_id ON wholesalers(remote_id)',
    );
    await d.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_remote_id ON payments(remote_id)',
    );

    await d.execute('''
      INSERT INTO wholesalers(
        name, firm_name, gst_no, phone, address,
        created_at, updated_at, is_dirty, deleted_at
      )
      SELECT c.name, c.firm_name, c.gst_no, c.phone, c.address,
             c.created_at, c.created_at, 1, NULL
      FROM bill_customers c
      WHERE c.customer_type = 'wholesaler'
        AND NOT EXISTS (
          SELECT 1 FROM wholesalers w
          WHERE w.name = c.name COLLATE NOCASE
        )
    ''');
    await d.execute('''
      UPDATE bill_customers
      SET wholesaler_id = (
        SELECT w.id FROM wholesalers w
        WHERE w.name = bill_customers.name COLLATE NOCASE
        ORDER BY w.id LIMIT 1
      )
      WHERE customer_type = 'wholesaler' AND wholesaler_id IS NULL
    ''');
    await d.execute('''
      UPDATE local_bills
      SET wholesaler_id = (
        SELECT c.wholesaler_id FROM bill_customers c
        WHERE c.id = local_bills.customer_id
      )
      WHERE customer_type = 'wholesaler' AND wholesaler_id IS NULL
    ''');
    await d.execute('''
      UPDATE local_bills
      SET updated_at = COALESCE(updated_at, created_at),
          is_dirty = CASE WHEN remote_id IS NULL THEN 1 ELSE is_dirty END
      WHERE updated_at IS NULL OR (remote_id IS NULL AND is_dirty = 0)
    ''');
    await d.execute('''
      UPDATE local_bill_items
      SET created_at = COALESCE(created_at, 0),
          updated_at = COALESCE(updated_at, created_at),
          is_dirty = CASE WHEN remote_id IS NULL THEN 1 ELSE is_dirty END
      WHERE created_at IS NULL OR updated_at IS NULL
         OR (remote_id IS NULL AND is_dirty = 0)
    ''');
  }

  static Future<void> _ensureOpeningDue(DatabaseExecutor d) =>
      _addColumnIfMissing(
          d, 'wholesalers', 'opening_due', 'REAL NOT NULL DEFAULT 0');

  static Future<void> _upgradeBillingSync(DatabaseExecutor d) async {
    for (final table in [
      'wholesalers',
      'local_bills',
      'local_bill_items',
      'payments'
    ]) {
      await _addColumnIfMissing(d, table, 'remote_id', 'TEXT');
      await _addColumnIfMissing(d, table, 'updated_at', 'INTEGER');
      await _addColumnIfMissing(
          d, table, 'is_dirty', 'INTEGER NOT NULL DEFAULT 1');
      await _addColumnIfMissing(d, table, 'deleted_at', 'INTEGER');
      await _addColumnIfMissing(
          d, table, 'is_deleted', 'INTEGER NOT NULL DEFAULT 0');
      await d.execute('''
        UPDATE "$table" SET is_deleted = 1,
          deleted_at = COALESCE(deleted_at, updated_at, created_at, 0)
        WHERE deleted_at IS NOT NULL OR is_deleted = 1
      ''');
      final unsynced = await d.query(table,
          columns: ['id'], where: "remote_id IS NULL OR remote_id = ''");
      for (final row in unsynced) {
        await d.rawUpdate(
          'UPDATE "$table" SET remote_id = ?, is_dirty = 1, '
          'updated_at = COALESCE(updated_at, created_at, 0) WHERE id = ?',
          [_uuid(), row['id']],
        );
      }
    }
  }

  // A bill and its upfront receipt share a cloud ID across their separate
  // tables so two devices upgrading the same bill can upsert one receipt.
  static Future<void> backfillBillReceipts(
    DatabaseExecutor d, {
    int? billId,
    bool imported = false,
  }) async {
    final bills = await d.rawQuery('''
      SELECT b.id, b.remote_id, b.wholesaler_id, b.paid_amount,
             b.payment_mode, b.created_at
      FROM local_bills b
      WHERE b.deleted_at IS NULL AND b.paid_amount > 0
        AND b.wholesaler_id IS NOT NULL
        AND ${billId == null ? '1' : 'b.id = ?'}
        AND NOT EXISTS (SELECT 1 FROM payments p WHERE p.bill_id = b.id)
    ''', [if (billId != null) billId]);
    for (final bill in bills) {
      final remoteId = bill['remote_id'] as String? ?? _uuid();
      if (bill['remote_id'] == null) {
        await d.update(
          'local_bills',
          {'remote_id': remoteId, 'is_dirty': 1},
          where: 'id = ?',
          whereArgs: [bill['id']],
        );
      }
      await d.insert('payments', {
        'remote_id': remoteId,
        'bill_id': bill['id'],
        'wholesaler_id': bill['wholesaler_id'],
        'amount': bill['paid_amount'],
        'mode':
            bill['payment_mode'] == 'online' ? 'online' : defaultPaymentMode,
        'paid_on': bill['created_at'],
        'created_at': bill['created_at'],
        'updated_at': bill['created_at'],
        'is_backfilled': billId == null || imported ? 1 : 0,
        'is_dirty': 1,
      });
    }
  }

  // Retail receipts are stored on the bill so they sync with it. Wholesaler
  // receipts come from the payment ledger.
  static const _incomeReceipts = '''
    SELECT p.id, p.bill_id, p.amount, p.mode, p.paid_on, p.deleted_at,
           COALESCE(b.customer_name, w.name) AS customer
    FROM payments p
    LEFT JOIN local_bills b ON b.id = p.bill_id
    LEFT JOIN wholesalers w ON w.id = p.wholesaler_id
    WHERE p.deleted_at IS NULL
      AND (p.bill_id IS NULL OR (b.id IS NOT NULL AND b.deleted_at IS NULL))
    UNION ALL
    SELECT b.id, b.id, b.paid_amount, b.payment_mode, b.created_at,
           b.deleted_at, b.customer_name
    FROM local_bills b
    WHERE b.customer_type = 'retail' AND b.deleted_at IS NULL AND b.paid_amount > 0
  ''';

  Future<List<Map<String, Object?>>> getIncomePayments() async =>
      (await db).rawQuery(_incomeReceipts);

  Future<IncomeTotals> getIncomeTotals(
      DateTime selected, IncomePeriod period) async {
    final row = (await (await db).rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN mode = 'online' THEN amount ELSE 0 END),0) AS online,
        COALESCE(SUM(CASE WHEN mode = 'online' THEN 0 ELSE amount END),0) AS cash
      FROM ($_incomeReceipts)
      WHERE paid_on >= ? AND paid_on < ?
    ''', _incomeRange(selected, period))).single;
    return IncomeTotals(
        online: (row['online'] as num).toDouble(),
        cash: (row['cash'] as num).toDouble());
  }

  List<int> _incomeRange(DateTime selected, IncomePeriod period) {
    final month = period == IncomePeriod.year ? 1 : selected.month;
    final day = period == IncomePeriod.day ? selected.day : 1;
    final start = DateTime.utc(selected.year, month, day);
    final end = switch (period) {
      IncomePeriod.day => DateTime.utc(selected.year, month, day + 1),
      IncomePeriod.month => DateTime.utc(selected.year, month + 1),
      IncomePeriod.year => DateTime.utc(selected.year + 1),
    };
    return [kolkataMidnight(start), kolkataMidnight(end)];
  }

  Future<List<Map<String, Object?>>> getIncomeTransactions(
    DateTime selected,
    IncomePeriod period,
  ) async =>
      (await db).rawQuery('''
    SELECT receipt.amount, receipt.mode, receipt.bill_id, receipt.customer,
           receipt.paid_on,
           (SELECT GROUP_CONCAT(variant, ' • ') FROM (
              SELECT TRIM(COALESCE(i.color, '') || ' ' || COALESCE(i.size, '')) AS variant
              FROM local_bill_items i
              WHERE i.bill_id = receipt.bill_id AND i.deleted_at IS NULL
              ORDER BY i.id
            ) WHERE variant <> '') AS variants
    FROM ($_incomeReceipts) receipt
    WHERE receipt.paid_on >= ? AND receipt.paid_on < ?
    ORDER BY receipt.paid_on DESC, receipt.id DESC
  ''', _incomeRange(selected, period));

  static const _wholesalerBalances = '''
    SELECT w.id, w.opening_due, COALESCE((
      SELECT SUM(b.total) FROM local_bills b WHERE b.wholesaler_id=w.id AND b.deleted_at IS NULL
    ),0) AS billed, COALESCE((
      SELECT SUM(p.amount) FROM payments p LEFT JOIN local_bills b ON b.id=p.bill_id
      WHERE p.wholesaler_id=w.id AND p.deleted_at IS NULL AND
        (p.bill_id IS NULL OR (b.wholesaler_id=w.id AND b.deleted_at IS NULL))
    ),0) AS paid FROM wholesalers w WHERE w.deleted_at IS NULL
  ''';

  WholesalerTotals _balanceFromRow(Map<String, Object?> row) {
    final paid = (row['paid'] as num).toDouble();
    final balance = (row['opening_due'] as num) + (row['billed'] as num) - paid;
    return WholesalerTotals(
        paid: paid, due: max(0, _roundCurrency(balance.toDouble())));
  }

  Future<Map<int, WholesalerTotals>> getWholesalerTotals(
    Iterable<Map<String, Object?>> wholesalers,
  ) async {
    final ids = wholesalers.map((w) => w['id']).toList();
    final totals = <int, WholesalerTotals>{};
    final d = await db;
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, min(i + 500, ids.length));
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await d.rawQuery(
          '$_wholesalerBalances AND w.id IN ($placeholders)', chunk);
      for (final row in rows) {
        totals[row['id'] as int] = _balanceFromRow(row);
      }
    }
    return totals;
  }

  Future<double> getOutstandingWholesalerDue() async =>
      (await getOutstandingWholesalerSummary()).due;

  Future<({double due, int count})> getOutstandingWholesalerSummary() async {
    final rows = await (await db).rawQuery(_wholesalerBalances);
    var due = 0.0;
    var count = 0;
    for (final row in rows) {
      final balance = _balanceFromRow(row).due;
      due += balance;
      if (balance > 0) count++;
    }
    return (due: due, count: count);
  }

  Future<List<Map<String, Object?>>> getOutstandingWholesalerBills(
          int id) async =>
      (await db).rawQuery('''
        SELECT b.id, b.created_at, b.will_pay_on, ROUND(b.total - COALESCE((
          SELECT SUM(p.amount) FROM payments p
          WHERE p.bill_id = b.id AND p.deleted_at IS NULL
        ), 0), 2) AS remaining_due
        FROM local_bills b
        WHERE b.wholesaler_id = ? AND b.deleted_at IS NULL
        GROUP BY b.id HAVING remaining_due > 0
        ORDER BY b.created_at
      ''', [id]);

  static Future<void> _addColumnIfMissing(
    DatabaseExecutor d,
    String table,
    String column,
    String definition, {
    String? backfill,
  }) async {
    final columns = await d.rawQuery('PRAGMA table_info("$table")');
    if (columns.any((entry) => entry['name'] == column)) return;
    await d.execute('ALTER TABLE "$table" ADD COLUMN "$column" $definition');
    if (backfill != null) {
      await d.execute('UPDATE "$table" SET "$column" = $backfill');
    }
  }

  static Future<void> _createBoxInventoryTables(DatabaseExecutor d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS box_inventory(
        id TEXT PRIMARY KEY,
        remote_id TEXT UNIQUE,
        bangle_id INTEGER NOT NULL UNIQUE,
        sealed_boxes INTEGER NOT NULL DEFAULT 0,
        configured INTEGER NOT NULL DEFAULT 0,
        recipe_json TEXT NOT NULL DEFAULT '[]',
        open_boxes_json TEXT NOT NULL DEFAULT '[]',
        is_bundle INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0
      )''');
  }

  static Future<void> _createBoxSaleOutbox(DatabaseExecutor d) => d.execute('''
    CREATE TABLE IF NOT EXISTS box_sale_outbox(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      operation_id TEXT NOT NULL UNIQUE,
      box_inventory_id TEXT NOT NULL,
      mode TEXT NOT NULL,
      color TEXT,
      size TEXT,
      quantity INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      bill_id INTEGER,
      attempts INTEGER NOT NULL DEFAULT 0
    )''');

  static Future<void> _createBoxCorrectionOutbox(DatabaseExecutor d) =>
      d.execute('''
    CREATE TABLE IF NOT EXISTS box_correction_outbox(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      operation_id TEXT NOT NULL UNIQUE,
      box_inventory_id TEXT NOT NULL,
      action TEXT NOT NULL,
      color TEXT,
      size TEXT,
      box_id TEXT,
      opened_sealed INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0
    )''');

  Future<int> createBoxInventory({
    required Bangle cover,
    required int sealedBoxes,
    required List<BoxVariant> variants,
    bool isBundle = false,
    bool openBundle = false,
    bool wholeOnly = false,
    List<BoxVariant> looseVariants = const [],
  }) async {
    if ((wholeOnly ? sealedBoxes != 0 : openBundle ? (!isBundle || sealedBoxes != 0) : sealedBoxes < 0 || (sealedBoxes == 0 && looseVariants.isEmpty)) || variants.isEmpty) {
      throw ArgumentError('Stock needs a positive quantity of each variant.');
    }
    if (isBundle) {
      final totalBoxes = variants.fold<int>(
          0, (total, variant) => total + variant.boxesPerBundle);
      if (variants.any((variant) =>
              variant.color.trim().isEmpty ||
              variant.size.trim().isEmpty ||
              variant.boxesPerBundle < 1 ||
              variant.setsPerBox != 0) ||
          variants
                  .map((variant) => variant.color.trim().toLowerCase())
                  .toSet()
                  .length !=
              1 ||
          variants.first.color.trim().toLowerCase() !=
              cover.color.trim().toLowerCase() ||
          (openBundle ? totalBoxes >= 20 : totalBoxes != 20)) {
        throw ArgumentError(
            'A bundle must contain exactly 20 boxes of one colour.');
      }
    } else if (variants.any((variant) =>
        variant.color.trim().isEmpty ||
        variant.size.trim().isEmpty ||
        (wholeOnly ? variant.setsPerBox != 0 || variant.boxesPerBundle < 1 : variant.setsPerBox < 1))) {
      throw ArgumentError('A box needs a positive quantity of each variant.');
    }
    final recipe = <String, (int, int)>{};
    for (final variant in variants) {
      final key = '${variant.color.trim()}\\u001f${variant.size.trim()}';
      recipe.update(
        key,
        (value) => (
          value.$1 + variant.setsPerBox,
          value.$2 + variant.boxesPerBundle,
        ),
        ifAbsent: () => (variant.setsPerBox, variant.boxesPerBundle),
      );
    }
    final normalized = recipe.entries.map((entry) {
      final parts = entry.key.split('\\u001f');
      return BoxVariant(
        color: parts[0],
        size: parts[1],
        setsPerBox: entry.value.$1,
        boxesPerBundle: entry.value.$2,
      );
    }).toList();
    final quantityPerContainer = normalized.fold<int>(
      0,
      (total, variant) =>
          total + variant.quantityPerContainer(isBundle: isBundle),
    );
    final initialLoose = wholeOnly || openBundle ? normalized : looseVariants;
    if (!wholeOnly && initialLoose.any((v) => v.boxesPerBundle < 1 || !normalized.any((n) => n.color == v.color && n.size == v.size))) {
      throw ArgumentError('Invalid leftover box variant.');
    }
    final looseCount = initialLoose.fold<int>(0, (sum, v) => sum + v.boxesPerBundle);
    if (!wholeOnly && looseCount >= 20) throw ArgumentError('Too many leftover boxes.');
    final totalUnits = sealedBoxes * quantityPerContainer + looseCount;
    final d = await db;
    return d.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final map = cover.toMap()
        ..remove('id')
        ..['boxes'] = sealedBoxes
        ..['sets'] = totalUnits
        ..['quantity'] = totalUnits + sealedBoxes;
      map['remote_id'] = _uuid();
      map['updated_at'] = now;
      map['is_dirty'] = 1;
      map['is_deleted'] = 0;
      final bangleId = await txn.insert('bangles', map);
      await txn.insert('box_inventory', {
        'id': _uuid(),
        'remote_id': _uuid(),
        'bangle_id': bangleId,
        'sealed_boxes': sealedBoxes,
        'configured': 1,
        'recipe_json': jsonEncode(normalized.map((v) => {...v.toJson(), if (wholeOnly) 'whole_only': true}).toList()),
        'open_boxes_json': initialLoose.isNotEmpty ? jsonEncode([{'id': _uuid(), 'contents': [for (final v in initialLoose) {'color': v.color, 'size': v.size, 'sets_left': v.boxesPerBundle}]}]) : '[]',
        'is_bundle': (isBundle || wholeOnly) ? 1 : 0,
        'updated_at': now,
        'is_dirty': 1,
        'is_deleted': 0,
      });
      return bangleId;
    });
  }

  Future<BoxInventory?> getBoxInventory(int bangleId) async {
    final rows = await (await db).query(
      'box_inventory',
      where: 'bangle_id = ? AND is_deleted = 0',
      whereArgs: [bangleId],
      limit: 1,
    );
    return rows.isEmpty ? null : _readBoxInventory(rows.single);
  }

  Future<BoxInventory> adjustBoxStock({
    required int bangleId,
    required String action,
    String? color,
    String? size,
  }) async {
    const actions = {'add_set', 'remove_set', 'add_box', 'remove_box'};
    if (!actions.contains(action)) {
      throw ArgumentError.value(action, 'action', 'Unknown box correction.');
    }
    if ((action == 'add_set' || action == 'remove_set') &&
        ((color?.trim().isEmpty ?? true) || (size?.trim().isEmpty ?? true))) {
      throw ArgumentError('Choose the set colour and size.');
    }

    final d = await db;
    await d.transaction((txn) async {
      final groups = await txn.query(
        'box_inventory',
        where: 'bangle_id = ? AND is_deleted = 0 AND configured = 1',
        whereArgs: [bangleId],
        limit: 1,
      );
      if (groups.isEmpty) {
        throw StateError('Configured box stock was not found.');
      }
      final group = groups.single;
      final isBundle = (group['is_bundle'] as int? ?? 0) == 1;
      final recipe = (jsonDecode(group['recipe_json'] as String) as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      if (recipe.isEmpty) throw StateError('The box has no saved contents.');
      final openBoxes = (jsonDecode(group['open_boxes_json'] as String) as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      var sealed = group['sealed_boxes'] as int;
      var setsDelta = 0;
      String? targetBoxId;
      var openedSealed = false;
      var addedVariant = false;
      final recipeSets = recipe.fold<int>(0,
          (total, variant) => total + ((isBundle ? variant['boxes_per_bundle'] : variant['sets_per_box']) as num).toInt());

      Map<String, dynamic> newOpenBox() => {
            'id': _uuid(),
            'contents': [
              for (final variant in recipe)
                {
                  'color': variant['color'],
                  'size': variant['size'],
                  'sets_left': ((isBundle ? variant['boxes_per_bundle'] : variant['sets_per_box']) as num).toInt(),
                },
            ],
          };

      if (action == 'add_set' || action == 'remove_set') {
        final chosenColor = color!.trim();
        final chosenSize = size!.trim();
        if (!recipe.any((variant) =>
            variant['color'] == chosenColor && variant['size'] == chosenSize)) {
          if (action != 'add_set') {
            throw StateError('That colour and size are not in this box recipe.');
          }
          recipe.add({
            'color': chosenColor,
            'size': chosenSize,
            'sets_per_box': 0,
            'boxes_per_bundle': 0,
            if (recipe.every((variant) => variant['whole_only'] == true))
              'whole_only': true,
          });
          addedVariant = true;
        }
        var boxIndex = openBoxes.indexWhere((box) {
          final contents = (box['contents'] as List)
              .map((raw) => Map<String, dynamic>.from(raw as Map));
          return contents.any((entry) =>
              entry['color'] == chosenColor &&
              entry['size'] == chosenSize &&
              (action == 'add_set' || (entry['sets_left'] as num).toInt() > 0));
        });
        if (boxIndex < 0 && action == 'add_set') {
          final box = {'id': _uuid(), 'contents': [{'color': chosenColor, 'size': chosenSize, 'sets_left': 0}]};
          openBoxes.add(box);
          boxIndex = openBoxes.length - 1;
        }
        if (boxIndex < 0) {
          if (sealed < 1) {
            throw StateError(action == 'add_set'
                ? 'No sealed or open box is available for this set.'
                : 'No $chosenColor $chosenSize set is available to remove.');
          }
          sealed--;
          final box = newOpenBox();
          openBoxes.add(box);
          targetBoxId = box['id'] as String;
          openedSealed = true;
          boxIndex = openBoxes.length - 1;
        }
        final box = openBoxes[boxIndex];
        targetBoxId ??= box['id'] as String;
        final contents = (box['contents'] as List)
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList();
        final contentIndex = contents.indexWhere((entry) =>
            entry['color'] == chosenColor && entry['size'] == chosenSize);
        if (contentIndex < 0) {
          throw StateError('The selected set is not in this box.');
        }
        final current = (contents[contentIndex]['sets_left'] as num).toInt();
        if (action == 'remove_set' && current < 1) {
          throw StateError('No matching set remains in this box.');
        }
        contents[contentIndex]['sets_left'] =
            current + (action == 'add_set' ? 1 : -1);
        box['contents'] = contents;
        setsDelta = action == 'add_set' ? 1 : -1;
      } else if (action == 'add_box') {
        sealed++;
        setsDelta = recipeSets;
      } else if (sealed == 0 && openBoxes.isNotEmpty) {
        final box = openBoxes.removeAt(0);
        targetBoxId = box['id'] as String;
        setsDelta = -(box['contents'] as List).fold<int>(
          0,
          (total, raw) => total + ((raw as Map)['sets_left'] as num).toInt(),
        );
      } else {
        if (sealed < 1) throw StateError('No box is available to remove.');
        sealed--;
        setsDelta = -recipeSets;
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final bangles = await txn.query(
        'bangles',
        columns: ['sets', 'remote_id'],
        where: 'id = ? AND is_deleted = 0',
        whereArgs: [bangleId],
        limit: 1,
      );
      if (bangles.isEmpty) throw StateError('Box stock item no longer exists.');
      final bangle = bangles.single;
      final sets = (bangle['sets'] as int) + setsDelta;
      if (sets < 0) {
        throw StateError('The correction would make set stock negative.');
      }

      await txn.update(
        'box_inventory',
        {
          'sealed_boxes': sealed,
          if (addedVariant) 'recipe_json': jsonEncode(recipe),
          'open_boxes_json': jsonEncode(openBoxes),
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [group['id']],
      );
      await txn.update(
        'bangles',
        {
          'sets': sets,
          'boxes': sealed,
          'quantity': sets + sealed,
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [bangleId],
      );

      final remoteId = bangle['remote_id'] as String?;
      if (remoteId != null && remoteId.isNotEmpty) {
        await txn.insert('box_correction_outbox', {
          'operation_id': _uuid(),
          'box_inventory_id': group['id'],
          'action': action,
          'color': action.endsWith('_set') ? color!.trim() : null,
          'size': action.endsWith('_set') ? size!.trim() : null,
          'box_id': targetBoxId,
          'opened_sealed': openedSealed ? 1 : 0,
          'created_at': now,
          'attempts': 0,
        });
      }
    });

    final inventory = await getBoxInventory(bangleId);
    if (inventory == null) {
      throw StateError('Updated box stock could not be loaded.');
    }
    return inventory;
  }

  Future<BoxInventory> renameBoxVariant(int bangleId, BoxVariant original,
      String color, String size) async {
    if (color.trim().isEmpty || size.trim().isEmpty) {
      throw ArgumentError('Choose a colour and size.');
    }
    final d = await db;
    await d.transaction((txn) async {
      final group = (await txn.query('box_inventory',
          where: 'bangle_id = ? AND is_deleted = 0 AND configured = 1',
          whereArgs: [bangleId])).single;
      final recipe = (jsonDecode(group['recipe_json'] as String) as List)
          .cast<Map<String, dynamic>>();
      bool matches(Map<String, dynamic> row) =>
          row['color'] == original.color && row['size'] == original.size;
      final source = recipe.where(matches).single;
      if (source['color'] == color && source['size'] == size) return;
      if (recipe.any((row) => !matches(row) &&
          (row['color'] as String).toLowerCase() == color.toLowerCase() &&
          (row['size'] as String).toLowerCase() == size.toLowerCase())) {
        throw StateError('That colour and size already exist.');
      }
      if ((await txn.query('local_bill_items', columns: ['id'],
          where: 'box_inventory_id = ? AND (box_sale_mode = ? OR '
              '(box_sale_color = ? AND box_sale_size = ?)) AND deleted_at IS NULL',
          whereArgs: [group['id'], 'box', original.color, original.size],
          limit: 1)).isNotEmpty ||
          (await txn.query('box_sale_outbox', columns: ['id'],
              where: 'box_inventory_id = ?', whereArgs: [group['id']], limit: 1)).isNotEmpty) {
        throw StateError('This stock has a bill or pending sale that uses its variant.');
      }
      if (group['is_bundle'] == 1 && source['whole_only'] != true &&
          (source['boxes_per_bundle'] as num? ?? 0) > 0 &&
          recipe.any((row) => !matches(row) &&
              (row['boxes_per_bundle'] as num? ?? 0) > 0 &&
              (row['color'] as String).toLowerCase() != color.toLowerCase())) {
        throw StateError('A sealed bundle must keep one colour.');
      }
      final opened = (jsonDecode(group['open_boxes_json'] as String) as List)
          .cast<Map<String, dynamic>>();
      for (final row in [
        source,
        for (final box in opened)
          ...(box['contents'] as List).cast<Map<String, dynamic>>().where(matches),
      ]) {
        row['color'] = color;
        row['size'] = size;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.update('box_inventory', {
        'recipe_json': jsonEncode(recipe),
        'open_boxes_json': jsonEncode(opened),
        'updated_at': now,
        'is_dirty': 1,
      }, where: 'id = ?', whereArgs: [group['id']]);
      await txn.insert('box_correction_outbox', {
        'operation_id': _uuid(),
        'box_inventory_id': group['id'],
        'action': 'rename_variant',
        // Rename carries the old and new values in the existing outbox.
        'color': jsonEncode([original.color, color]),
        'size': jsonEncode([original.size, size]),
        'created_at': now,
      });
    });
    return (await getBoxInventory(bangleId))!;
  }

  Future<Map<int, BoxInventory>> getBoxInventories() async {
    final rows = await (await db).rawQuery('''
      SELECT boxes.* FROM box_inventory boxes
      JOIN bangles ON bangles.id = boxes.bangle_id
      WHERE boxes.is_deleted = 0 AND bangles.is_deleted = 0
    ''');
    return {
      for (final row in rows) row['bangle_id'] as int: _readBoxInventory(row)
    };
  }

  BoxInventory _readBoxInventory(Map<String, Object?> row) {
    final recipeJson = jsonDecode(row['recipe_json'] as String) as List;
    final openJson = jsonDecode(row['open_boxes_json'] as String) as List;
    final openBoxes = openJson.map((raw) {
      final box = Map<String, dynamic>.from(raw as Map);
      final contents = (box['contents'] as List).map((rawContent) {
        final content = Map<String, dynamic>.from(rawContent as Map);
        return BoxVariant(
          color: content['color'] as String,
          size: content['size'] as String,
          setsPerBox: 0,
          remainingSets: (content['sets_left'] as num).toInt(),
        );
      }).toList();
      return OpenStockBox(
        id: box['id'] as String,
        contents: contents,
      );
    }).toList();
    return BoxInventory(
      id: row['id'] as String,
      bangleId: row['bangle_id'] as int,
      sealedBoxes: row['sealed_boxes'] as int,
      configured: row['configured'] == 1,
      variants: recipeJson
          .map((raw) => BoxVariant.fromJson(Map<String, dynamic>.from(raw)))
          .toList(),
      openBoxes: openBoxes,
      isBundle: (row['is_bundle'] as int? ?? 0) == 1,
    );
  }

  Future<void> setBoxRecipe({
    required int bangleId,
    required List<BoxVariant> variants,
  }) async {
    if (variants.isEmpty ||
        variants.any((v) =>
            v.color.trim().isEmpty ||
            v.size.trim().isEmpty ||
            v.setsPerBox < 1)) {
      throw ArgumentError('Every box needs at least one valid variant.');
    }
    final grouped = <String, BoxVariant>{};
    for (final variant in variants) {
      final key = '${variant.color.trim()}\\u001f${variant.size.trim()}';
      final previous = grouped[key];
      grouped[key] = BoxVariant(
        color: variant.color.trim(),
        size: variant.size.trim(),
        setsPerBox: variant.setsPerBox + (previous?.setsPerBox ?? 0),
      );
    }
    final d = await db;
    await d.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final existing = await txn.query(
        'box_inventory',
        where: 'bangle_id = ? AND is_deleted = 0',
        whereArgs: [bangleId],
        limit: 1,
      );
      if (existing.isEmpty) throw StateError('Box stock was not found.');
      final row = existing.single;
      final open = jsonDecode(row['open_boxes_json'] as String) as List;
      if (open.isNotEmpty) {
        throw StateError('Cannot change a recipe while boxes are open.');
      }
      final recipe = grouped.values.toList();
      final boxes = row['sealed_boxes'] as int;
      final setsPerBox =
          recipe.fold<int>(0, (total, variant) => total + variant.setsPerBox);
      final bangleRows = await txn.query(
        'bangles',
        columns: ['sets', 'remote_id'],
        where: 'id = ?',
        whereArgs: [bangleId],
        limit: 1,
      );
      final currentSets = bangleRows.single['sets'] as int;
      final newSets = currentSets + boxes * setsPerBox;
      final remoteId = bangleRows.single['remote_id'] as String?;
      if (remoteId != null && remoteId.isNotEmpty && boxes * setsPerBox > 0) {
        await _enqueueStockDelta(
          txn,
          remoteId: remoteId,
          setsDelta: boxes * setsPerBox,
          boxesDelta: 0,
          createdAt: now,
        );
      }
      await txn.update(
        'box_inventory',
        {
          'configured': 1,
          'recipe_json': jsonEncode(recipe.map((v) => v.toJson()).toList()),
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'bangle_id = ?',
        whereArgs: [bangleId],
      );
      await txn.update(
        'bangles',
        {
          'sets': newSets,
          'quantity': newSets + boxes,
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [bangleId],
      );
    });
  }

  Future<void> sellBoxStock({
    required int bangleId,
    required String mode,
    String? color,
    String? size,
    required int quantity,
  }) async {
    if ((mode != 'loose' && mode != 'box') || quantity < 1) {
      throw ArgumentError('Invalid box sale.');
    }
    if (mode == 'loose' && (color == null || size == null)) {
      throw ArgumentError('Choose the loose-set colour and size.');
    }
    final d = await db;
    await d.transaction((txn) async {
      final groups = await txn.query(
        'box_inventory',
        where: 'bangle_id = ? AND is_deleted = 0',
        whereArgs: [bangleId],
        limit: 1,
      );
      if (groups.isEmpty) throw StateError('Box inventory was not found.');
      final group = groups.single;
      if (group['configured'] != 1) {
        throw StateError('Staff must enter this box’s contents first.');
      }
      final isBundle = (group['is_bundle'] as int? ?? 0) == 1;
      final recipe = (jsonDecode(group['recipe_json'] as String) as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      var sealed = group['sealed_boxes'] as int;
      final openBoxes = (jsonDecode(group['open_boxes_json'] as String) as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      var setsDelta = 0;
      if (mode == 'box') {
        if (quantity > sealed) {
          throw StateError('Only $sealed sealed boxes are available.');
        }
        sealed -= quantity;
        setsDelta = -recipe.fold<int>(
          0,
          (sum, variant) =>
              sum +
              ((isBundle
                          ? variant['boxes_per_bundle']
                          : variant['sets_per_box']) as num)
                      .toInt() *
                  quantity,
        );
      } else {
        for (var sold = 0; sold < quantity; sold++) {
          var boxIndex = openBoxes.indexWhere((box) {
            final contents = (box['contents'] as List)
                .map((raw) => Map<String, dynamic>.from(raw as Map));
            return contents.any((entry) =>
                entry['color'] == color &&
                entry['size'] == size &&
                (entry['sets_left'] as num).toInt() > 0);
          });
          if (boxIndex < 0) {
            if (sealed < 1) {
              throw StateError(
                'No open or sealed ${isBundle ? 'bundle box' : 'set'} has $color $size remaining.',
              );
            }
            sealed--;
            openBoxes.add({
              'id': _uuid(),
              'contents': [
                for (final variant in recipe)
                  {
                    'color': variant['color'],
                    'size': variant['size'],
                    'sets_left': isBundle
                        ? variant['boxes_per_bundle']
                        : variant['sets_per_box'],
                  },
              ],
            });
            boxIndex = openBoxes.length - 1;
          }
          final box = openBoxes[boxIndex];
          final contents = (box['contents'] as List)
              .map((raw) => Map<String, dynamic>.from(raw as Map))
              .toList();
          final contentIndex = contents.indexWhere((entry) =>
              entry['color'] == color &&
              entry['size'] == size &&
              (entry['sets_left'] as num).toInt() > 0);
          if (contentIndex < 0) {
            throw StateError(
                'The selected ${isBundle ? 'box' : 'set'} is not in this stock.');
          }
          contents[contentIndex]['sets_left'] =
              (contents[contentIndex]['sets_left'] as num).toInt() - 1;
          box['contents'] = contents;
          setsDelta--;
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final remainingSets = (await txn.query('bangles',
              columns: ['sets'], where: 'id = ?', whereArgs: [bangleId]))
          .single['sets'] as int;
      final updatedSets = remainingSets + setsDelta;
      final bangleRows = await txn.query(
        'bangles',
        columns: ['boxes', 'remote_id'],
        where: 'id = ?',
        whereArgs: [bangleId],
        limit: 1,
      );
      await txn.update(
        'box_inventory',
        {
          'sealed_boxes': sealed,
          'open_boxes_json': jsonEncode(openBoxes),
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [group['id']],
      );
      await txn.update(
        'bangles',
        {
          'sets': updatedSets,
          'boxes': sealed,
          'quantity': updatedSets + sealed,
          'updated_at': now,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [bangleId],
      );
      final remoteId = bangleRows.single['remote_id'] as String?;
      final groupRemoteId = group['remote_id'] as String?;
      if (remoteId != null &&
          remoteId.isNotEmpty &&
          groupRemoteId != null &&
          groupRemoteId.isNotEmpty) {
        await txn.insert('box_sale_outbox', {
          'operation_id': _uuid(),
          'box_inventory_id': group['id'],
          'mode': mode,
          'color': color,
          'size': size,
          'quantity': quantity,
          'created_at': now,
          'attempts': 0,
        });
      }
    });
  }

  Future<List<Map<String, Object?>>> getBillCustomers(
    String customerType,
  ) async {
    if (customerType != 'wholesaler' && customerType != 'retail') {
      throw ArgumentError.value(customerType, 'customerType');
    }
    if (customerType == 'wholesaler') {
      return (await db).rawQuery('''
        SELECT c.*
        FROM bill_customers c
        JOIN wholesalers w ON w.id = c.wholesaler_id
        WHERE c.customer_type = ? AND w.deleted_at IS NULL
        ORDER BY c.name COLLATE NOCASE
      ''', [customerType]);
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
    checkOptionalPhone(_trimOrNull(phone));
    final trimmedName = name.trim();
    if ((customerType != 'wholesaler' && customerType != 'retail') ||
        trimmedName.isEmpty) {
      throw ArgumentError('A valid customer type and name are required.');
    }
    final d = await db;
    return d.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.insert(
        'bill_customers',
        {
          'customer_type': customerType,
          'name': trimmedName,
          'firm_name': _trimOrNull(firmName),
          'gst_no': _trimOrNull(gstNo),
          'phone': _trimOrNull(phone),
          'address': _trimOrNull(address),
          'created_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final rows = await txn.query(
        'bill_customers',
        where: 'customer_type = ? AND name = ? COLLATE NOCASE',
        whereArgs: [customerType, trimmedName],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Could not save customer "$trimmedName".');
      }
      if (customerType == 'wholesaler') {
        await _ensureWholesalerForCustomer(txn, rows.single);
      }
      return rows.single['id'] as int;
    });
  }

  Future<void> updateWholesalerContact(int id,
      {String? phone, String? address, int? expectedPayDate}) async {
    final normalizedPhone = _trimOrNull(phone);
    checkOptionalPhone(normalizedPhone);
    await (await db).transaction((txn) async {
      final contact = {
        'phone': normalizedPhone,
        'address': _trimOrNull(address)
      };
      final count = await txn.update(
          'wholesalers',
          {
            ...contact,
            'expected_pay_date': expectedPayDate,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
            'is_dirty': 1,
          },
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id]);
      if (count != 1) throw StateError('Wholesaler not found.');
      await txn.update('bill_customers', contact,
          where: 'wholesaler_id = ?', whereArgs: [id]);
    });
  }

  Future<int> saveWholesaler({
    int? id,
    required String name,
    String? firmName,
    String? gstNo,
    String? phone,
    String? address,
    int? expectedPayDate,
    double? openingDue,
  }) async {
    checkOptionalPhone(_trimOrNull(phone));
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('A wholesaler name is required.');
    }
    if (openingDue != null && !isValidOpeningDue(openingDue)) {
      throw ArgumentError.value(openingDue, 'openingDue');
    }
    final d = await db;
    return d.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final values = <String, Object?>{
        'name': trimmedName,
        'firm_name': _trimOrNull(firmName),
        'gst_no': _trimOrNull(gstNo),
        'phone': _trimOrNull(phone),
        'address': _trimOrNull(address),
        'expected_pay_date': expectedPayDate,
        if (openingDue != null) 'opening_due': openingDue,
        'updated_at': now,
        'is_dirty': 1,
        'deleted_at': null,
        'is_deleted': 0,
      };
      final wholesalerId = id ??
          await txn.insert(
            'wholesalers',
            {...values, 'created_at': now, 'remote_id': _uuid()},
          );
      if (id != null) {
        await txn.update(
          'wholesalers',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
      }

      final customers = await txn.query(
        'bill_customers',
        columns: ['id'],
        where: 'wholesaler_id = ?',
        whereArgs: [wholesalerId],
        limit: 1,
      );
      final customerValues = <String, Object?>{
        'name': trimmedName,
        'firm_name': _trimOrNull(firmName),
        'gst_no': _trimOrNull(gstNo),
        'phone': _trimOrNull(phone),
        'address': _trimOrNull(address),
      };
      if (customers.isEmpty) {
        await txn.insert('bill_customers', {
          ...customerValues,
          'customer_type': 'wholesaler',
          'wholesaler_id': wholesalerId,
          'created_at': now,
        });
      } else {
        await txn.update(
          'bill_customers',
          customerValues,
          where: 'id = ?',
          whereArgs: [customers.single['id']],
        );
      }
      return wholesalerId;
    });
  }

  Future<void> setWholesalerExpectedPayDate({
    required int wholesalerId,
    required int? expectedPayDate,
  }) async {
    final d = await db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = await d.update(
      'wholesalers',
      {
        'expected_pay_date': expectedPayDate,
        'updated_at': now,
        'is_dirty': 1,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [wholesalerId],
    );
    if (changed == 0) {
      throw StateError('The wholesaler no longer exists.');
    }
  }

  Future<int> recordWholesalerPayment({
    required int wholesalerId,
    int? billId,
    required double amount,
    String mode = defaultPaymentMode,
    required int paidOn,
    String? note,
    int? collectionAt,
    double? collectionExpected,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Must be greater than zero.');
    }
    if (mode != 'cash' && mode != 'online') {
      throw ArgumentError.value(mode, 'mode');
    }
    final d = await db;
    return d.transaction((txn) async {
      final wholesaler = await txn.query(
        'wholesalers',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [wholesalerId],
        limit: 1,
      );
      if (wholesaler.isEmpty) {
        throw StateError('The wholesaler no longer exists.');
      }
      if (collectionAt != null &&
          collectionExpected != null &&
          collectionExpected > 0) {
        final received = (await txn.rawQuery('''
          SELECT COALESCE(SUM(amount), 0) AS total FROM payments
          WHERE wholesaler_id = ? AND collection_at = ? AND deleted_at IS NULL
        ''', [wholesalerId, collectionAt])).single['total'] as num;
        if (received >= collectionExpected - .005) {
          throw StateError('This collection is already fully received.');
        }
      }
      if (billId != null) {
        final bill = await txn.query(
          'local_bills',
          columns: ['id'],
          where: 'id = ? AND wholesaler_id = ? AND deleted_at IS NULL',
          whereArgs: [billId, wholesalerId],
          limit: 1,
        );
        if (bill.isEmpty) {
          throw StateError(
              'The selected bill does not belong to this wholesaler.');
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      return txn.insert('payments', {
        'remote_id': _uuid(),
        'wholesaler_id': wholesalerId,
        'bill_id': billId,
        'amount': amount,
        'mode': mode,
        'paid_on': paidOn,
        'note': _trimOrNull(note),
        if (collectionAt != null) 'collection_at': collectionAt,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
        'deleted_at': null,
      });
    });
  }

  static Future<int> _ensureWholesalerForCustomer(
    DatabaseExecutor txn,
    Map<String, Object?> customer,
  ) async {
    final linkedId = customer['wholesaler_id'] as int?;
    if (linkedId != null) return linkedId;
    final name = customer['name'] as String;
    final matches = await txn.query(
      'wholesalers',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [name],
      orderBy: 'id',
      limit: 1,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final wholesalerId = matches.isNotEmpty
        ? matches.single['id'] as int
        : await txn.insert('wholesalers', {
            'remote_id': _uuid(),
            'name': name,
            'firm_name': customer['firm_name'],
            'gst_no': customer['gst_no'],
            'phone': customer['phone'],
            'address': customer['address'],
            'created_at': now,
            'updated_at': now,
            'is_dirty': 1,
            'deleted_at': null,
          });
    await txn.update(
      'bill_customers',
      {'wholesaler_id': wholesalerId},
      where: 'id = ?',
      whereArgs: [customer['id']],
    );
    return wholesalerId;
  }

  Future<int> saveBill({
    required int customerId,
    required String customerType,
    required List<Map<String, Object?>> items,
    double discountPercent = 0,
    double transportationCharge = 0,
    double packingCharge = 0,
    double paidAmount = 0,
    String paymentMode = defaultPaymentMode,
    DateTime? createdAt,
    DateTime? expectedDate,
  }) async {
    if (items.isEmpty) throw ArgumentError('A bill needs at least one item.');
    if (customerType != 'wholesaler' && customerType != 'retail') {
      throw ArgumentError.value(customerType, 'customerType');
    }
    if (!transportationCharge.isFinite ||
        transportationCharge < 0 ||
        !packingCharge.isFinite ||
        packingCharge < 0 ||
        (customerType == 'retail' &&
            (transportationCharge != 0 || packingCharge != 0))) {
      throw ArgumentError('Invalid bill charges.');
    }
    if (!discountPercent.isFinite ||
        discountPercent < 0 ||
        discountPercent > 100 ||
        !paidAmount.isFinite ||
        paidAmount < 0 ||
        (paymentMode != 'cash' && paymentMode != 'online')) {
      throw ArgumentError('Discount or paid amount is invalid.');
    }
    if (customerType == 'retail' && (discountPercent != 0 || paidAmount != 0)) {
      throw ArgumentError(
          'Retail bills are paid in full and do not accept a discount or a partial payment.');
    }
    final billDate = createdAt ?? DateTime.now();
    final dueDate = expectedDate == null ? null : kolkataMidnight(expectedDate);
    if (dueDate != null &&
        (customerType != 'wholesaler' ||
            dueDate < kolkataMidnight(kolkataDate(billDate)))) {
      throw ArgumentError(
          'Expected date must be on or after the wholesaler bill date.');
    }
    final now = billDate.millisecondsSinceEpoch;
    final d = await db;
    return d.transaction((txn) async {
      final customers = await txn.query(
        'bill_customers',
        columns: [
          'id',
          'name',
          'wholesaler_id',
          'firm_name',
          'gst_no',
          'phone',
          'address'
        ],
        where: 'id = ? AND customer_type = ?',
        whereArgs: [customerId, customerType],
        limit: 1,
      );
      if (customers.isEmpty) {
        throw StateError('Select a valid customer before creating the bill.');
      }
      final wholesalerId = customerType == 'wholesaler'
          ? await _ensureWholesalerForCustomer(txn, customers.single)
          : null;

      final prepared = <Map<String, Object?>>[];
      final stockByBangle = <int, Map<String, Object?>>{};
      final soldByBangle = <int, Map<String, int>>{};
      var total = 0.0;
      final boxLines = <(String, Object?, Object?, Object?)>{};
      for (final item in items) {
        final bangleId = item['bangle_id'];
        final sets = item['sets'];
        final boxes = item['boxes'];
        final unitPrice = item['unit_price'];
        final boxInventoryId = item['box_inventory_id'];
        if (boxInventoryId is String) {
          final mode = item['sale_mode'];
          final quantity = item['quantity'];
          final color = item['color'];
          final size = item['size'];
          if (bangleId is! int ||
              (mode != 'loose' && mode != 'box') ||
              quantity is! int ||
              quantity < 1 ||
              unitPrice is! num ||
              !unitPrice.isFinite ||
              unitPrice < 0 ||
              (mode == 'loose' && (color is! String || size is! String))) {
            throw ArgumentError('Box bill item quantity or price is invalid.');
          }
          if (!boxLines.add((
            boxInventoryId,
            mode,
            mode == 'loose' ? color : null,
            mode == 'loose' ? size : null
          ))) {
            throw ArgumentError('Duplicate box variant: $color · $size.');
          }
          final operationId = _uuid();
          final sale = await _applyBoxSale(
            txn,
            bangleId: bangleId,
            mode: mode as String,
            color: color as String?,
            size: size as String?,
            quantity: quantity,
            expectedGroupId: boxInventoryId,
            operationId: operationId,
          );
          final lineTotal = quantity * unitPrice.toDouble();
          total += lineTotal;
          final isBundle = sale['is_bundle'] as bool? ?? false;
          prepared.add({
            'bangle_id': bangleId,
            'sets': mode == 'loose' && !isBundle ? quantity : 0,
            'boxes': mode == 'box' || isBundle ? quantity : 0,
            if (isBundle) 'unit': mode == 'box' ? 'bundle' : 'box',
            'unit_price': unitPrice.toDouble(),
            'line_total': lineTotal,
            'description': sale['description'],
            'color': mode == 'loose' ? color : 'Assorted',
            'size': mode == 'loose' ? size : 'Assorted',
            'box_inventory_id': boxInventoryId,
            'box_sale_mode': mode,
            'box_sale_color': mode == 'loose' ? color : null,
            'box_sale_size': mode == 'loose' ? size : null,
            'box_sale_quantity': quantity,
            'box_operation_id': operationId,
          });
          continue;
        }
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
      if (customerType == 'retail' && payableTotal <= 0) {
        throw ArgumentError('A paid retail bill needs a positive total.');
      }
      if (paidAmount > payableTotal) {
        throw ArgumentError('Paid amount cannot exceed the bill total.');
      }
      final received = customerType == 'retail' ? payableTotal : paidAmount;
      final dueAmount = _roundCurrency(payableTotal - received);

      final billId = await txn.insert('local_bills', {
        'remote_id': _uuid(),
        'customer_id': customerId,
        'customer_type': customerType,
        'customer_name': customers.single['name'],
        'wholesaler_id': wholesalerId,
        'total': payableTotal,
        'subtotal': total,
        'discount_percent': appliedDiscountPercent,
        'discount_amount': discountAmount,
        'transportation_charge': _roundCurrency(transportationCharge),
        'packing_charge': _roundCurrency(packingCharge),
        'paid_amount': received,
        'due_amount': dueAmount,
        'will_pay_on': dueDate,
        'payment_mode': received > 0 ? paymentMode : null,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
      if (paidAmount > 0) await backfillBillReceipts(txn, billId: billId);
      for (final item in prepared) {
        await txn.insert('local_bill_items', {
          'remote_id': _uuid(),
          'bill_id': billId,
          'bangle_id': item['bangle_id'],
          'description': item['description'],
          'color': item['color'],
          'size': item['size'],
          'unit': item['unit'] ??
              _unitLabel(
                item['sets'] as int,
                item['boxes'] as int,
              ),
          'sets': item['sets'],
          'boxes': item['boxes'],
          'quantity': (item['sets'] as int) + (item['boxes'] as int),
          'unit_price': item['unit_price'],
          'line_total': item['line_total'],
          'box_inventory_id': item['box_inventory_id'],
          'box_sale_mode': item['box_sale_mode'],
          'box_sale_color': item['box_sale_color'],
          'box_sale_size': item['box_sale_size'],
          'box_sale_quantity': item['box_sale_quantity'],
          'created_at': now,
          'updated_at': now,
          'is_dirty': 1,
        });
        if (item['box_operation_id'] case final String operationId) {
          await txn.update(
            'box_sale_outbox',
            {'bill_id': billId},
            where: 'operation_id = ?',
            whereArgs: [operationId],
          );
        }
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

  Future<void> deleteBill(int billId) async {
    final d = await db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await d.transaction((txn) async {
      final bills = await txn.query(
        'local_bills',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [billId],
        limit: 1,
      );
      if (bills.isEmpty) throw StateError('Bill no longer exists.');

      final items = await txn.query(
        'local_bill_items',
        where: 'bill_id = ? AND deleted_at IS NULL',
        whereArgs: [billId],
        orderBy: 'id',
      );
      final regularStock = <int, Map<String, int>>{};
      for (final item in items) {
        final boxInventoryId = item['box_inventory_id'];
        final mode = item['box_sale_mode'];
        if (boxInventoryId != null || mode != null) {
          if (boxInventoryId is! String ||
              (mode != 'loose' && mode != 'box') ||
              item['box_sale_quantity'] is! int) {
            throw StateError('Bill item has invalid box-sale details.');
          }
          await _restoreBoxSale(txn, item, now);
          continue;
        }

        final bangleId = item['bangle_id'];
        if (bangleId is! int) {
          throw StateError('Bill item has no stock item to restore.');
        }
        final stock =
            regularStock.putIfAbsent(bangleId, () => {'sets': 0, 'boxes': 0});
        stock['sets'] = stock['sets']! + (item['sets'] as int);
        stock['boxes'] = stock['boxes']! + (item['boxes'] as int);
      }

      for (final entry in regularStock.entries) {
        final rows = await txn.query(
          'bangles',
          columns: ['sets', 'boxes', 'remote_id'],
          where: 'id = ?',
          whereArgs: [entry.key],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw StateError(
              'Cannot restore stock for a missing inventory item.');
        }
        final row = rows.single;
        final sets = (row['sets'] as int) + entry.value['sets']!;
        final boxes = (row['boxes'] as int) + entry.value['boxes']!;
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
          whereArgs: [entry.key],
        );
        final remoteId = row['remote_id'] as String?;
        if (remoteId != null && remoteId.isNotEmpty) {
          await _enqueueStockDelta(
            txn,
            remoteId: remoteId,
            setsDelta: entry.value['sets']!,
            boxesDelta: entry.value['boxes']!,
            createdAt: now,
          );
        }
      }

      await txn.delete(
        'box_sale_outbox',
        where: 'bill_id = ?',
        whereArgs: [billId],
      );
      await txn.update(
        'local_bills',
        {
          'deleted_at': now,
          'updated_at': now,
          'is_deleted': 1,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [billId],
      );
      await txn.update(
        'local_bill_items',
        {
          'deleted_at': now,
          'updated_at': now,
          'is_deleted': 1,
          'is_dirty': 1,
        },
        where: 'bill_id = ? AND deleted_at IS NULL',
        whereArgs: [billId],
      );
      await txn.update(
        'payments',
        {
          'deleted_at': now,
          'updated_at': now,
          'is_deleted': 1,
          'is_dirty': 1,
        },
        where: 'bill_id = ? AND deleted_at IS NULL',
        whereArgs: [billId],
      );
    });
  }

  Future<void> _restoreBoxSale(
    Transaction txn,
    Map<String, Object?> item,
    int now,
  ) async {
    final bangleId = item['bangle_id'];
    final boxInventoryId = item['box_inventory_id'] as String;
    final mode = item['box_sale_mode'] as String;
    final quantity = item['box_sale_quantity'] as int;
    if (bangleId is! int || quantity < 1) {
      throw StateError('Bill item has invalid box-sale details.');
    }

    final groups = await txn.query(
      'box_inventory',
      where: 'id = ? AND bangle_id = ?',
      whereArgs: [boxInventoryId, bangleId],
      limit: 1,
    );
    final bangles = await txn.query(
      'bangles',
      columns: ['sets', 'remote_id'],
      where: 'id = ?',
      whereArgs: [bangleId],
      limit: 1,
    );
    if (groups.isEmpty || bangles.isEmpty) {
      throw StateError('Cannot restore a missing box inventory item.');
    }
    final group = groups.single;
    final isBundle = (group['is_bundle'] as int? ?? 0) == 1;
    final recipe = (jsonDecode(group['recipe_json'] as String) as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    var sealed = group['sealed_boxes'] as int;
    final openBoxes = (jsonDecode(group['open_boxes_json'] as String) as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    var setsDelta = 0;

    if (mode == 'box') {
      final quantityPerContainer = recipe.fold<int>(
        0,
        (sum, variant) =>
            sum +
            ((isBundle ? variant['boxes_per_bundle'] : variant['sets_per_box'])
                    as num)
                .toInt(),
      );
      if (quantityPerContainer < 1) {
        throw StateError('Cannot restore a box with an empty recipe.');
      }
      sealed += quantity;
      setsDelta = quantityPerContainer * quantity;
    } else {
      final color = item['box_sale_color'];
      final size = item['box_sale_size'];
      final variant = recipe
          .where((entry) => entry['color'] == color && entry['size'] == size)
          .firstOrNull;
      if (color is! String || size is! String || variant == null) {
        throw StateError('Cannot restore a missing box variant.');
      }
      final capacity = ((isBundle
              ? variant['boxes_per_bundle']
              : variant['sets_per_box']) as num)
          .toInt();
      for (var restored = 0; restored < quantity; restored++) {
        var boxIndex = openBoxes.indexWhere((box) {
          final contents = (box['contents'] as List)
              .map((raw) => Map<String, dynamic>.from(raw as Map));
          return contents.any((entry) =>
              entry['color'] == color &&
              entry['size'] == size &&
              (entry['sets_left'] as num).toInt() < capacity);
        });
        if (boxIndex < 0) {
          if (sealed > 0) sealed--;
          openBoxes.add({
            'id': _uuid(),
            'contents': [
              for (final entry in recipe)
                {
                  'color': entry['color'],
                  'size': entry['size'],
                  'sets_left': 0,
                },
            ],
          });
          boxIndex = openBoxes.length - 1;
        }
        final contents = (openBoxes[boxIndex]['contents'] as List)
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList();
        final variantIndex = contents.indexWhere(
            (entry) => entry['color'] == color && entry['size'] == size);
        if (variantIndex < 0) {
          throw StateError('Cannot restore a missing box variant.');
        }
        contents[variantIndex]['sets_left'] =
            (contents[variantIndex]['sets_left'] as num).toInt() + 1;
        openBoxes[boxIndex]['contents'] = contents;
        setsDelta++;
      }
    }

    final sets = (bangles.single['sets'] as int) + setsDelta;
    await txn.update(
      'box_inventory',
      {
        'sealed_boxes': sealed,
        'open_boxes_json': jsonEncode(openBoxes),
        'updated_at': now,
        'is_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [boxInventoryId],
    );
    await txn.update(
      'bangles',
      {
        'sets': sets,
        'boxes': sealed,
        'quantity': sets + sealed,
        'updated_at': now,
        'is_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [bangleId],
    );
  }

  Future<Map<String, Object?>> _applyBoxSale(
    Transaction txn, {
    required int bangleId,
    required String mode,
    required String? color,
    required String? size,
    required int quantity,
    required String expectedGroupId,
    required String operationId,
  }) async {
    final rows = await txn.query(
      'box_inventory',
      where: 'bangle_id = ? AND is_deleted = 0',
      whereArgs: [bangleId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Box stock was not found.');
    final group = rows.single;
    if (group['id'] != expectedGroupId) {
      throw StateError('Box inventory changed. Reload the bill and try again.');
    }
    if ((await txn.query('box_correction_outbox',
        columns: ['id'],
        where: 'box_inventory_id = ? AND action = ?',
        whereArgs: [expectedGroupId, 'rename_variant'],
        limit: 1)).isNotEmpty) {
      throw StateError('Sync the colour or size edit before selling this stock.');
    }
    if (group['configured'] != 1) {
      throw StateError('Staff must enter this box’s contents first.');
    }
    final isBundle = (group['is_bundle'] as int? ?? 0) == 1;
    final recipe = (jsonDecode(group['recipe_json'] as String) as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    var sealed = group['sealed_boxes'] as int;
    final openBoxes = (jsonDecode(group['open_boxes_json'] as String) as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    var setsDelta = 0;
    if (mode == 'box') {
      if (quantity > sealed) throw StateError('Not enough sealed boxes.');
      sealed -= quantity;
      setsDelta = -recipe.fold<int>(
        0,
        (sum, v) =>
            sum +
            ((isBundle ? v['boxes_per_bundle'] : v['sets_per_box']) as num)
                    .toInt() *
                quantity,
      );
    } else {
      final variant = recipe
          .where((entry) => entry['color'] == color && entry['size'] == size)
          .firstOrNull;
      final quantityPerContainer = variant == null
          ? 0
          : ((isBundle ? variant['boxes_per_bundle'] : variant['sets_per_box'])
                  as num)
              .toInt();
      final available = sealed * quantityPerContainer +
          openBoxes.fold<int>(
              0,
              (total, box) =>
                  total +
                  (box['contents'] as List)
                      .where((entry) =>
                          entry['color'] == color && entry['size'] == size)
                      .fold<int>(
                          0,
                          (sum, entry) =>
                              sum + (entry['sets_left'] as num).toInt()));
      if (quantity > available) {
        throw StateError(
            'Only $available sets of $color · $size are available.');
      }
      for (var sold = 0; sold < quantity; sold++) {
        var index = openBoxes.indexWhere((box) {
          final contents = (box['contents'] as List)
              .map((raw) => Map<String, dynamic>.from(raw as Map));
          return contents.any((entry) =>
              entry['color'] == color &&
              entry['size'] == size &&
              (entry['sets_left'] as num).toInt() > 0);
        });
        if (index < 0) {
          if (sealed < 1) {
            throw StateError('No matching set remains in a box.');
          }
          sealed--;
          openBoxes.add({
            'id': _uuid(),
            'contents': [
              for (final v in recipe)
                {
                  'color': v['color'],
                  'size': v['size'],
                  'sets_left':
                      isBundle ? v['boxes_per_bundle'] : v['sets_per_box'],
                },
            ],
          });
          index = openBoxes.length - 1;
        }
        final box = openBoxes[index];
        final contents = (box['contents'] as List)
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList();
        final at = contents.indexWhere((entry) =>
            entry['color'] == color &&
            entry['size'] == size &&
            (entry['sets_left'] as num).toInt() > 0);
        if (at < 0) throw StateError('The selected variant is not available.');
        contents[at]['sets_left'] =
            (contents[at]['sets_left'] as num).toInt() - 1;
        box['contents'] = contents;
        setsDelta--;
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final bangleRows = await txn.query(
      'bangles',
      columns: ['sets', 'boxes', 'remote_id', 'description'],
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [bangleId],
      limit: 1,
    );
    if (bangleRows.isEmpty) throw StateError('Box stock no longer exists.');
    final bangle = bangleRows.single;
    final newSets = (bangle['sets'] as int) + setsDelta;
    if (newSets < 0) throw StateError('Not enough sets remain in this box.');
    await txn.update(
      'box_inventory',
      {
        'sealed_boxes': sealed,
        'open_boxes_json': jsonEncode(openBoxes),
        'updated_at': now,
        'is_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [group['id']],
    );
    await txn.update(
      'bangles',
      {
        'sets': newSets,
        'boxes': sealed,
        'quantity': newSets + sealed,
        'updated_at': now,
        'is_dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [bangleId],
    );
    final remoteId = bangle['remote_id'] as String?;
    final groupRemoteId = group['remote_id'] as String?;
    if (remoteId != null &&
        remoteId.isNotEmpty &&
        groupRemoteId != null &&
        groupRemoteId.isNotEmpty) {
      await txn.insert('box_sale_outbox', {
        'operation_id': operationId,
        'box_inventory_id': group['id'],
        'mode': mode,
        'color': color,
        'size': size,
        'quantity': quantity,
        'created_at': now,
      });
    }
    return {
      'description': bangle['description'],
      'is_bundle': isBundle,
    };
  }

  Future<Bangle?> getStockItem(int id) async {
    final rows = await (await db)
        .query('bangles', where: 'id = ? AND is_deleted = 0', whereArgs: [id]);
    return rows.isEmpty ? null : Bangle.fromMap(rows.single);
  }

  Future<List<Bangle>> getAll({bool includeEmbeddings = true}) async {
    final d = await db;
    final rows = await d.query('bangles',
        columns: includeEmbeddings
            ? null
            : const [
                'id',
                'imagePath',
                'image_remote_path',
                'type',
                'description',
                'color',
                'size',
                'unit',
                'quantity',
                'sets',
                'boxes',
                'createdAt',
                'created_at',
                'added_by',
              ],
        where: 'is_deleted = 0',
        orderBy: 'createdAt DESC');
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
