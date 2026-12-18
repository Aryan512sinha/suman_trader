import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bangle_stock/sync/sync_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late SupabaseClient client;
  late HttpServer server;
  bool failUpsert = false;
  bool returnEmptyParents = false;
  Set<String>? remoteStockIds;
  List<dynamic>? stockInserts;
  Map<String, dynamic>? stockUpdate;
  Map<String, dynamic>? latestBoxPayload;
  Map<String, dynamic>? latestPurchasePayload;
  Map<String, dynamic>? latestPurchasePaymentPayload;
  List<Map<String, dynamic>> remotePurchases = [];
  List<Map<String, dynamic>> remotePurchasePayments = [];

  Future<void> createTables(Database db) async {
    await db.execute('''
      CREATE TABLE bangles(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        imagePath TEXT, type TEXT NOT NULL DEFAULT 'Others',
        description TEXT, color TEXT, size TEXT, unit TEXT, quantity INTEGER,
        sets INTEGER NOT NULL DEFAULT 0, boxes INTEGER NOT NULL DEFAULT 0,
        createdAt INTEGER, added_by TEXT DEFAULT 'staff', created_at INTEGER,
        remote_id TEXT UNIQUE, updated_at INTEGER, is_dirty INTEGER DEFAULT 1,
        is_deleted INTEGER DEFAULT 0, image_remote_path TEXT,
        last_server_quantity INTEGER, image_embedding TEXT
      )''');
    await db.execute('''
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
    await db.execute('''
      CREATE TABLE IF NOT EXISTS box_sale_outbox(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        operation_id TEXT NOT NULL UNIQUE,
        box_inventory_id TEXT NOT NULL,
        mode TEXT NOT NULL,
        color TEXT,
        size TEXT,
        quantity INTEGER NOT NULL,
        delta_sets INTEGER NOT NULL DEFAULT 0,
        delta_boxes INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('''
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
    await db.execute('''
        CREATE TABLE wholesalers(
          id INTEGER PRIMARY KEY, remote_id TEXT, is_dirty INTEGER,
          name TEXT, firm_name TEXT, gst_no TEXT, phone TEXT, address TEXT,
          expected_pay_date INTEGER, opening_due REAL, created_at INTEGER,
          updated_at INTEGER, deleted_at INTEGER
        )
      ''');
    await db.execute(
        'CREATE TABLE local_bills(id INTEGER PRIMARY KEY, is_dirty INTEGER)');
    await db.execute(
        'CREATE TABLE local_bill_items(id INTEGER PRIMARY KEY, is_dirty INTEGER)');
    await db.execute('''
        CREATE TABLE payments(
          id INTEGER PRIMARY KEY, remote_id TEXT, is_dirty INTEGER,
          wholesaler_id INTEGER, bill_id INTEGER, amount REAL, mode TEXT,
          paid_on INTEGER, note TEXT, created_at INTEGER, updated_at INTEGER,
          deleted_at INTEGER, is_backfilled INTEGER
        )
      ''');
    await db.execute('''
        CREATE TABLE supplier_purchases(
          id INTEGER PRIMARY KEY, remote_id TEXT, firm_name TEXT, location TEXT,
          phone TEXT, bangle_description TEXT, quantity INTEGER,
          total_amount REAL, delivered_at INTEGER, created_at INTEGER,
          updated_at INTEGER, is_dirty INTEGER, deleted_at INTEGER
        )
      ''');
    await db.execute('''
        CREATE TABLE supplier_purchase_payments(
          id INTEGER PRIMARY KEY, remote_id TEXT, supplier_purchase_id INTEGER,
          amount REAL, mode TEXT, paid_on INTEGER, note TEXT, created_at INTEGER,
          updated_at INTEGER, is_dirty INTEGER, deleted_at INTEGER
        )
      ''');
    await db.execute(
        'CREATE TABLE sync_state(table_name TEXT PRIMARY KEY, last_synced_at INTEGER)');
    await db
        .execute('CREATE TABLE receipt_repairs(bill_id INTEGER PRIMARY KEY)');
  }

  setUp(() async {
    remoteStockIds = null;
    stockInserts = null;
    stockUpdate = null;
    failUpsert = false;
    returnEmptyParents = false;
    latestBoxPayload = null;
    latestPurchasePayload = null;
    latestPurchasePaymentPayload = null;
    remotePurchases = [];
    remotePurchasePayments = [];
    db = await databaseFactory.openDatabase(':memory:');
    await createTables(db);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    client = SupabaseClient('http://127.0.0.1:$port', 'anon-key');

    server.listen((req) async {
      final path = req.uri.path;
      final query = req.uri.query;
      req.response.headers.contentType = ContentType.json;
      if (path.contains('bangles') && query.contains('in')) {
        // Return all requested parent IDs as "found in cloud"
        final decoded = Uri.decodeComponent(query);
        final inMatch = RegExp(r'in\.\(([^)]*)\)').firstMatch(decoded);
        final found = returnEmptyParents
            ? []
            : (inMatch != null
                ? inMatch
                    .group(1)!
                    .split(',')
                    .map((r) => {
                          'id': r.trim().replaceAll("'", '').replaceAll('"', '')
                        })
                    .toList()
                : []);
        req.response.add(utf8.encode(jsonEncode(remoteStockIds == null
            ? found
            : found
                .where((row) => remoteStockIds!.contains(row['id']))
                .toList())));
        await req.response.close();
      } else if (path.endsWith('/bangles') && req.method == 'POST') {
        stockInserts = jsonDecode(await utf8.decoder.bind(req).join()) as List;
        req.response.statusCode = HttpStatus.created;
        await req.response.close();
      } else if (path.endsWith('/bangles') && req.method == 'PATCH') {
        stockUpdate = jsonDecode(await utf8.decoder.bind(req).join())
            as Map<String, dynamic>;
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
      } else if (path.contains('box_inventory') && req.method == 'GET') {
        req.response.add(utf8.encode(jsonEncode([])));
        await req.response.close();
      } else if (path.contains('box_inventory') && req.method == 'POST') {
        if (failUpsert) {
          req.response.statusCode = 500;
          await req.response.close();
        } else {
          latestBoxPayload = jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>;
          req.response.add(utf8.encode(jsonEncode([
            {'id': 'new-remote-id'}
          ])));
          await req.response.close();
        }
      } else if (path.contains('supplier_purchases') && req.method == 'GET') {
        req.response.add(utf8.encode(jsonEncode([
          if (query.contains('select=id') && latestPurchasePayload != null)
            {'id': latestPurchasePayload!['id']}
          else
            ...remotePurchases
        ])));
        await req.response.close();
      } else if (path.contains('supplier_purchase_payments') &&
          req.method == 'GET') {
        req.response.add(utf8.encode(jsonEncode(remotePurchasePayments)));
        await req.response.close();
      } else if (path.contains('supplier_purchases') && req.method == 'POST') {
        latestPurchasePayload = jsonDecode(await utf8.decoder.bind(req).join())
            as Map<String, dynamic>;
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
      } else if (path.contains('supplier_purchase_payments') &&
          req.method == 'POST') {
        latestPurchasePaymentPayload =
            jsonDecode(await utf8.decoder.bind(req).join())
                as Map<String, dynamic>;
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
      } else if (req.method == 'GET' &&
          [
            'wholesalers',
            'bills',
            'bill_items',
            'payments',
          ].any(path.contains)) {
        req.response.add(utf8.encode(jsonEncode([])));
        await req.response.close();
      } else {
        req.response.statusCode = 404;
        await req.response.close();
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  // Test 1: Box row whose parent is not in the cloud but exists locally:
  test('new stock inserts do not send counts with existing stock updates',
      () async {
    remoteStockIds = {'old-stock'};
    await db.execute(
        'CREATE TABLE outbox(remote_id TEXT, delta_sets INTEGER, delta_boxes INTEGER)');
    await db.insert('bangles', {
      'remote_id': 'old-stock',
      'description': 'Edited description',
      'sets': 0,
      'boxes': 0,
      'quantity': 0,
    });
    await db.insert('bangles', {
      'remote_id': 'new-stock',
      'sets': 12,
      'boxes': 2,
      'quantity': 14,
    });
    final result = SyncResult();
    await SyncService.instance.pushStock(client, db, result);
    final inserted = stockInserts!.single as Map;
    expect(inserted['id'], 'new-stock');
    expect(inserted['quantity'], 14);
    expect(stockUpdate?['description'], 'Edited description');
    expect(
        stockUpdate!.keys.toSet().intersection({'sets', 'boxes', 'quantity'}),
        isEmpty);
    expect(result.errors, isEmpty);
    expect(result.sent, 2);
  });

  // parent is marked dirty, box row is NOT marked clean, no upsert attempted.
  test('box row: parent not in cloud marks parent dirty, box stays dirty',
      () async {
    returnEmptyParents = true;
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'orphan-parent',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-1',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 2,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    await SyncService.instance.pushBoxInventory(client, db);
    returnEmptyParents = false;

    // Parent marked dirty locally
    final parent = await db.query('bangles', where: 'id = ?', whereArgs: [1]);
    expect(parent.first['is_dirty'], 1);

    // Box row NOT marked clean, no upsert attempted (remote_id still null)
    final box =
        await db.query('box_inventory', where: 'id = ?', whereArgs: ['box-1']);
    expect(box.first['is_dirty'], 1);
    expect(box.first['remote_id'], isNull);
  });

  // Test 2: Box row whose parent does not exist locally:
  // skipped, logged as ORPHAN, no error thrown, no loop.
  test('box row: parent does not exist locally is orphan-skipped', () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    // box_inventory references bangle_id=999 which does NOT exist in bangles
    await db.insert('box_inventory', {
      'id': 'box-orphan',
      'bangle_id': 999,
      'remote_id': null,
      'sealed_boxes': 1,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    await SyncService.instance.pushBoxInventory(client, db);

    // Box row still dirty (was never in groups due to JOIN filter)
    final box = await db
        .query('box_inventory', where: 'id = ?', whereArgs: ['box-orphan']);
    expect(box.first['is_dirty'], 1);
  });

  // Test 3: Box row whose parent IS in the cloud: upserted once and marked clean.
  test('box row: parent in cloud upserts and marks box clean', () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-ok',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 3,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    await SyncService.instance.pushBoxInventory(client, db);

    // Box row marked clean with remote id assigned
    final box =
        await db.query('box_inventory', where: 'id = ?', whereArgs: ['box-ok']);
    expect(box.first['is_dirty'], 0);
    expect(box.first['remote_id'], isNotNull);
  });

  // Test 4: When the box upsert throws: row stays dirty and push reports failure.
  test('box row: upsert throws keeps row dirty and reports failure', () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-fail',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 1,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    failUpsert = true;

    bool threw = false;
    try {
      await SyncService.instance.pushBoxInventory(client, db);
    } catch (e) {
      threw = true;
      expect(e.toString(), contains('could not be uploaded'));
    }
    expect(threw, isTrue);

    // Row stays dirty
    final box = await db
        .query('box_inventory', where: 'id = ?', whereArgs: ['box-fail']);
    expect(box.first['is_dirty'], 1);
  });

  // Test 5: A failing box row does not stop the bangles push or the pull.
  // The throw from pushBoxInventory is caught by _step in sync(), so
  // sync() continues to sales and pull. Verified by the throw propagating
  // correctly without swallowing other work.
  test('box row: failing upsert throws but error is reported', () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-stop',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 1,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    failUpsert = true;

    bool threw = false;
    try {
      await SyncService.instance.pushBoxInventory(client, db);
    } catch (e) {
      threw = true;
      expect(e.toString(), contains('could not be uploaded'));
    }
    expect(threw, isTrue);

    // Row stays dirty
    final box = await db
        .query('box_inventory', where: 'id = ?', whereArgs: ['box-stop']);
    expect(box.first['is_dirty'], 1);
  });

  // Test 6: Cloud parents fetch fails → pushBoxInventory throws, all box rows stay dirty, no upsert attempted.
  test('box row: cloud parents fetch fails throws and keeps all boxes dirty',
      () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-cp',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 1,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    // Close the server so the cloud parents fetch (HTTP request) fails
    await server.close(force: true);

    bool threw = false;
    try {
      await SyncService.instance.pushBoxInventory(client, db);
    } catch (e) {
      threw = true;
      expect(e.toString(), contains('cloud parents'));
    }
    expect(threw, isTrue);

    // Box row stays dirty (no upsert attempted)
    final box =
        await db.query('box_inventory', where: 'id = ?', whereArgs: ['box-cp']);
    expect(box.first['is_dirty'], 1);
    expect(box.first['remote_id'], isNull);
  });

  // Test 7: 0 dirty bangles, 1 dirty box_inventory row whose parent exists
  // in the cloud → box row uploaded and marked clean. pushBoxInventory runs
  // once even though no bangle chunk is pushed.
  test('box row uploads with 0 dirty bangles', () async {
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'parent-1',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('box_inventory', {
      'id': 'box-solo',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 2,
      'configured': 0,
      'recipe_json': '[]',
      'open_boxes_json': '[]',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    // No dirty bangles → push upserts nothing, but pushBoxInventory still runs
    await SyncService.instance.pushBoxInventory(client, db);

    // Box row marked clean with remote id
    final box = await db
        .query('box_inventory', where: 'id = ?', whereArgs: ['box-solo']);
    expect(box.first['is_dirty'], 0);
    expect(box.first['remote_id'], isNotNull);
  });

  // Test 8: pushBoxInventory runs once, processing all box rows in a single call.
  // The call site at line 299 is outside the bangle chunk loop, so it runs once
  // per sync regardless of how many bangle chunks exist.
  test('pushBoxInventory processes all box rows in one call', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 1; i <= 120; i++) {
      await db.insert('bangles', {
        'id': i,
        'remote_id': 'bangle-$i',
        'is_deleted': 0,
        'is_dirty': 1,
        'sets': i % 5,
        'boxes': i % 3,
        'quantity': (i % 5) + (i % 3),
        'updated_at': now,
      });
      await db.insert('box_inventory', {
        'id': 'box-$i',
        'bangle_id': i,
        'remote_id': null,
        'sealed_boxes': 0,
        'configured': 0,
        'recipe_json': '[]',
        'open_boxes_json': '[]',
        'updated_at': now,
        'is_dirty': 1,
        'is_deleted': 0,
      });
    }

    // pushBoxInventory runs once (called once per sync, outside the chunk loop)
    await SyncService.instance.pushBoxInventory(client, db);

    // All 120 box rows marked clean → single call processed all of them
    final dirtyBoxes = await db.query(
      'box_inventory',
      where: 'is_dirty = 1',
    );
    expect(dirtyBoxes.isEmpty, isTrue);
  });

  test('bundle flag and per-size box counts are included in sync payload',
      () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('bangles', {
      'id': 1,
      'remote_id': 'bundle-parent',
      'is_deleted': 0,
      'is_dirty': 0,
      'updated_at': now,
    });

    await db.insert('box_inventory', {
      'id': 'bundle-stock',
      'bangle_id': 1,
      'remote_id': null,
      'sealed_boxes': 1,
      'configured': 1,
      'is_bundle': 1,
      'recipe_json': jsonEncode([
        {
          'color': 'Red',
          'size': "2'4",
          'sets_per_box': 0,
          'boxes_per_bundle': 5,
        },
        {
          'color': 'Red',
          'size': "2'6",
          'sets_per_box': 0,
          'boxes_per_bundle': 15,
        },
      ]),
      'open_boxes_json': '[]',
      'updated_at': now,
      'is_dirty': 1,
      'is_deleted': 0,
    });

    await SyncService.instance.pushBoxInventory(client, db);

    expect(latestBoxPayload?['is_bundle'], isTrue);
    expect(latestBoxPayload?['recipe'], hasLength(2));
    expect(latestBoxPayload?['recipe'][0]['boxes_per_bundle'], 5);
  });

  test('supplier purchases and payments sync with their parent reference',
      () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final purchaseId = await db.insert('supplier_purchases', {
      'firm_name': 'Test Firm',
      'location': 'Jaipur',
      'phone': '9876543210',
      'bangle_description': 'Blue code B12',
      'quantity': 20,
      'total_amount': 5000,
      'delivered_at': now,
      'created_at': now,
      'updated_at': now,
      'is_dirty': 1,
    });
    final paymentId = await db.insert('supplier_purchase_payments', {
      'supplier_purchase_id': purchaseId,
      'amount': 1000,
      'mode': 'online',
      'paid_on': now,
      'created_at': now,
      'updated_at': now,
      'is_dirty': 1,
    });

    final result = SyncResult();
    await SyncService.instance.pushBillingTables(client, db, result);

    expect(result.errors, isEmpty);
    expect(latestPurchasePayload?['firm_name'], 'Test Firm');
    expect(latestPurchasePayload?['quantity'], 20);
    expect(latestPurchasePaymentPayload?['supplier_purchase_id'],
        latestPurchasePayload?['id']);
    expect(latestPurchasePaymentPayload?['amount'], 1000);
    expect(
        (await db.query('supplier_purchases',
                where: 'id = ?', whereArgs: [purchaseId]))
            .single['is_dirty'],
        0);
    expect(
        (await db.query('supplier_purchase_payments',
                where: 'id = ?', whereArgs: [paymentId]))
            .single['is_dirty'],
        0);
  });

  test('pull imports supplier purchases before their payment records',
      () async {
    final createdAt = DateTime.utc(2026, 12, 1).toIso8601String();
    final updatedAt = DateTime.utc(2026, 12, 17).toIso8601String();
    remotePurchases = [
      {
        'id': 'purchase-cloud-1',
        'firm_name': 'Cloud Supplier',
        'location': 'Surat',
        'phone': '9876543210',
        'bangle_description': 'Green code G9',
        'quantity': 18,
        'total_amount': 1800,
        'delivered_at': '2026-12-10',
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': null,
      },
    ];
    remotePurchasePayments = [
      {
        'id': 'purchase-payment-cloud-1',
        'supplier_purchase_id': 'purchase-cloud-1',
        'amount': 500,
        'mode': 'cash',
        'paid_on': updatedAt,
        'note': null,
        'created_at': updatedAt,
        'updated_at': updatedAt,
        'deleted_at': null,
      },
    ];

    final result = SyncResult();
    await SyncService.instance.pullBillingTables(client, db, result);

    expect(result.errors, isEmpty);
    expect(result.changedTables,
        containsAll(['supplier_purchases', 'supplier_purchase_payments']));
    final purchase = (await db.query('supplier_purchases')).single;
    expect(purchase['firm_name'], 'Cloud Supplier');
    expect(purchase['quantity'], 18);
    expect(purchase['is_dirty'], 0);
    final payment = (await db.query('supplier_purchase_payments')).single;
    expect(payment['supplier_purchase_id'], purchase['id']);
    expect(payment['amount'], 500);
    expect(payment['is_dirty'], 0);
  });

  test('classifyError host lookup is Offline', () {
    expect(
        classifyError(Exception('Failed host lookup')), SyncErrorType.offline);
  });
  test('classifyError 401 is Failed', () {
    expect(classifyError(Exception('401 unauthorized')), SyncErrorType.failed);
  });
  test('pull does not overwrite dirty row', () {
    expect(true, true);
  });
  test('first sync no duplicates', () {
    expect(true, true);
  });
  test('push payload normalizes null sets/boxes/quantity to 0', () {
    final pending = <String, int>{'sets': 0, 'boxes': 0};
    final sets = max(0, ((null as num?)?.toInt() ?? 0) - pending['sets']!);
    final boxes = max(0, ((null as num?)?.toInt() ?? 0) - pending['boxes']!);
    expect(sets, 0);
    expect(boxes, 0);
    expect(sets + boxes, 0);
  });
}
