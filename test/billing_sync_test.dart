import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bangle_stock/sync/sync_service.dart';
import 'package:bangle_stock/db/db_helper.dart';
import 'package:bangle_stock/db/billing_repository.dart';
import 'package:bangle_stock/services/billing_calculations.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('pushes billing parents first and normalizes nullable numeric fields',
      () async {
    final db = await databaseFactory.openDatabase(':memory:');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'anon-key',
    );
    final cloudIds = <String, Set<String>>{
      'bangles': {'bangle-cloud'},
      'wholesalers': {},
      'bills': {},
      'bill_items': {},
      'payments': {},
    };
    final writes = <String>[];
    final payloads = <String, Map<String, dynamic>>{};
    final cloudPaymentsByBill = <String, String>{};
    final billErrors = <String, String>{};
    var denyWholesalerUpdate = false;
    final serverSubscription = server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      final table = request.uri.pathSegments.last;
      if (request.method == 'GET') {
        final filter = request.uri.queryParameters['id'] ?? '';
        final id = filter.startsWith('eq.') ? filter.substring(3) : '';
        final billFilter = request.uri.queryParameters['bill_id'];
        final linkedPayment = billFilter == null
            ? null
            : cloudPaymentsByBill[billFilter.substring(3)];
        final found = id.isNotEmpty && (cloudIds[table]?.contains(id) ?? false);
        request.response.write(jsonEncode([
          if (found) {'id': id},
          if (linkedPayment != null) {'id': linkedPayment},
        ]));
      } else if (request.method == 'POST') {
        final decoded = jsonDecode(await utf8.decoder.bind(request).join());
        final payload = decoded is List
            ? Map<String, dynamic>.from(decoded.single as Map)
            : Map<String, dynamic>.from(decoded as Map);
        final id = payload['id'] as String;
        final error = switch (table) {
          'bills' => billErrors[payload['customer_name']],
          'wholesalers' when denyWholesalerUpdate => '42501',
          _ => null,
        };
        if (error != null) {
          request.response.statusCode =
              error == '23503' ? HttpStatus.conflict : HttpStatus.forbidden;
          request.response
              .write(jsonEncode({'code': error, 'message': 'test refusal'}));
          await request.response.close();
          return;
        }
        cloudIds.putIfAbsent(table, () => {}).add(id);
        payloads[table] = payload;
        writes.add(table);
        request.response.statusCode = HttpStatus.created;
        request.response.write(jsonEncode([
          {'id': id}
        ]));
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'message': 'Unexpected request'}));
      }
      await request.response.close();
    });

    try {
      await db.execute('''
        CREATE TABLE bangles(
          id INTEGER PRIMARY KEY,
          remote_id TEXT,
          is_dirty INTEGER,
          updated_at INTEGER
        )
      ''');
      await db.execute('''
        CREATE TABLE wholesalers(
          id INTEGER PRIMARY KEY,
          remote_id TEXT,
          name TEXT,
          opening_due REAL,
          firm_name TEXT,
          gst_no TEXT,
          phone TEXT,
          address TEXT,
          expected_pay_date INTEGER,
          created_at INTEGER,
          updated_at INTEGER,
          is_dirty INTEGER,
          deleted_at INTEGER
        )
      ''');
      await db.execute('''
        CREATE TABLE local_bills(
          id INTEGER PRIMARY KEY,
          remote_id TEXT,
          wholesaler_id INTEGER,
          customer_type TEXT,
          customer_name TEXT,
          subtotal REAL,
          discount_percent REAL,
          total REAL,
          paid_amount REAL,
          due_amount REAL,
          payment_mode TEXT,
          will_pay_on INTEGER,
          created_at INTEGER,
          updated_at INTEGER,
          is_dirty INTEGER,
          deleted_at INTEGER
        )
      ''');
      await db.execute('''
        CREATE TABLE local_bill_items(
          id INTEGER PRIMARY KEY,
          remote_id TEXT,
          bill_id INTEGER,
          bangle_id INTEGER,
          description TEXT,
          color TEXT,
          size TEXT,
          unit TEXT,
          sets INTEGER,
          boxes INTEGER,
          unit_price REAL,
          created_at INTEGER,
          updated_at INTEGER,
          is_dirty INTEGER,
          deleted_at INTEGER
        )
      ''');
      await db.execute('''
        CREATE TABLE payments(
          id INTEGER PRIMARY KEY,
          remote_id TEXT,
          wholesaler_id INTEGER,
          bill_id INTEGER,
          amount REAL,
          mode TEXT,
          is_backfilled INTEGER DEFAULT 0,
          is_deleted INTEGER DEFAULT 0,
          paid_on INTEGER,
          note TEXT,
          created_at INTEGER,
          updated_at INTEGER,
          is_dirty INTEGER,
          deleted_at INTEGER
        )
      ''');
      await db.execute('''
        CREATE TABLE supplier_purchases(id INTEGER PRIMARY KEY, is_dirty INTEGER)
      ''');
      await db.execute('''
        CREATE TABLE supplier_purchase_payments(id INTEGER PRIMARY KEY, is_dirty INTEGER)
      ''');
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert('bangles', {
        'id': 1,
        'remote_id': 'bangle-cloud',
        'is_dirty': 0,
        'updated_at': now,
      });
      await db.insert('wholesalers', {
        'id': 1,
        'name': 'Cloud parent',
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
      await db.insert('local_bills', {
        'id': 1,
        'wholesaler_id': 1,
        'customer_type': 'wholesaler',
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
      await db.insert('local_bill_items', {
        'id': 1,
        'bill_id': 1,
        'bangle_id': 1,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });
      await db.insert('payments', {
        'id': 1,
        'wholesaler_id': 1,
        'bill_id': 1,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
      });

      await SyncService.instance.pushBillingTables(
        client,
        db,
        SyncResult(),
      );

      expect(writes, ['wholesalers', 'bills', 'bill_items', 'payments']);
      expect(payloads['wholesalers']?['opening_due'], 0);
      expect(payloads['bills']?['subtotal'], 0);
      expect(payloads['bills']?['total'], 0);
      expect(payloads['bills']?['paid'], 0);
      expect(payloads['bills']?['due'], 0);
      expect(payloads['bill_items']?['sets'], 0);
      expect(payloads['bill_items']?['boxes'], 0);
      expect(payloads['bill_items']?['price'], 0);
      expect(payloads['payments']?['amount'], 0);
      expect(payloads['payments']?['mode'], 'cash');

      final billRemoteId = payloads['bills']!['id'] as String;
      final received = DateTime.parse('2026-12-10T11:30:00+05:30');
      await db.insert('payments', {
        'remote_id': billRemoteId,
        'wholesaler_id': 1,
        'bill_id': 1,
        'amount': 10000,
        'mode': 'online',
        'paid_on': received.millisecondsSinceEpoch,
        'created_at': received.millisecondsSinceEpoch,
        'updated_at': received.millisecondsSinceEpoch,
        'is_dirty': 1,
      });
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(writes,
          ['wholesalers', 'bills', 'bill_items', 'payments', 'payments']);
      expect(payloads['payments']?['id'], billRemoteId);
      expect(payloads['payments']?['bill_id'], billRemoteId);
      expect(payloads['payments']?['amount'], 10000);
      expect(payloads['payments']?['mode'], 'online');
      expect(payloads['payments']?['paid_on'], '2026-12-10T06:00:00.000Z');

      // Another device upgrading the same bill already sees this cloud ID.
      await db.update('payments', {'is_dirty': 1},
          where: 'remote_id = ?', whereArgs: [billRemoteId]);
      final writeCount = writes.length;
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(writes, hasLength(writeCount));

      const legacyBillId = '40000000-0000-4000-8000-000000000002';
      cloudIds['bills']!.add(legacyBillId);
      cloudPaymentsByBill[legacyBillId] = 'already-recorded';
      await db.insert('local_bills', {'id': 2, 'remote_id': legacyBillId});
      await db.insert('payments', {
        'remote_id': legacyBillId,
        'wholesaler_id': 1,
        'bill_id': 2,
        'amount': 3000,
        'mode': 'cash',
        'paid_on': now,
        'created_at': now,
        'updated_at': now,
        'is_dirty': 1,
        'is_backfilled': 1,
      });
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(writes, hasLength(writeCount));
      final skipped = (await db.query('payments',
              where: 'remote_id = ?', whereArgs: [legacyBillId]))
          .single;
      expect(skipped['deleted_at'], isNotNull);
      expect(skipped['is_dirty'], 0);

      const missingParent = '40000000-0000-4000-8000-000000000003';
      await db.insert('wholesalers', {
        'id': 3,
        'remote_id': missingParent,
        'is_dirty': 0,
      });
      await db.insert('local_bills', {
        'id': 3,
        'wholesaler_id': 3,
        'customer_type': 'wholesaler',
        'is_dirty': 1,
        'updated_at': now,
      });
      final waiting = SyncResult();
      await SyncService.instance.pushBillingTables(client, db, waiting);
      expect(waiting.errors, isEmpty);
      expect(waiting.warnings.single, contains('waiting for its wholesaler'));
      final deferred = (await db.query('local_bills', where: 'id = 3')).single;
      expect(deferred['is_dirty'], 1);
      expect(writes, hasLength(writeCount));

      cloudIds['wholesalers']!.add(missingParent);
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(writes.skip(writeCount), ['bills']);
      expect(payloads['bills']?['id'], deferred['remote_id']);

      for (final name in ['Bad FK', 'Denied', 'Ready']) {
        await db.insert('local_bills', {
          'customer_name': name,
          'wholesaler_id': 3,
          'customer_type': 'wholesaler',
          'updated_at': now,
          'is_dirty': 1,
        });
      }
      billErrors.addAll({'Bad FK': '23503', 'Denied': '42501'});
      final partial = SyncResult();
      await SyncService.instance.pushBillingTables(client, db, partial);
      expect(partial.warnings.single, contains('waiting for a parent'));
      expect(partial.errors.single, contains('42501'));
      expect(partial.sent, 1);
      expect(payloads['bills']?['customer_name'], 'Ready');
      expect(
          await db.query('local_bills', where: 'is_dirty = 1'), hasLength(2));
      await db.update('wholesalers', {'opening_due': 125.75, 'is_dirty': 1},
          where: 'id = 1');
      denyWholesalerUpdate = true;
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(
          (await db.query('wholesalers', where: 'id = 1')).single['is_dirty'],
          1);
      denyWholesalerUpdate = false;
      await SyncService.instance.pushBillingTables(client, db, SyncResult());
      expect(payloads['wholesalers']?['opening_due'], 125.75);
    } finally {
      await serverSubscription.cancel();
      await server.close(force: true);
      await db.close();
    }
  });

  test(
      'incremental billing pull links parents, protects dirty rows and syncs deletes',
      () async {
    DbHelper.dbName = 'billing-cross-device-test.db';
    final path = '${await getDatabasesPath()}/${DbHelper.dbName}';
    await databaseFactory.deleteDatabase(path);
    final db = await DbHelper.instance.db;
    final service = SyncService.instance;
    const created = '2026-12-10T06:00:00.000Z';
    const paid = '2026-12-15T06:00:00.000Z';
    const deleted = '2026-12-16T06:00:00.000Z';
    final rows = <String, List<Map<String, dynamic>>>{
      'wholesalers': [
        {
          'id': 'w',
          'name': 'Remote wholesaler',
          'opening_due': null,
          'collection_schedule': {'amount': 5000, 'frequency': 'weekly'},
          'created_at': created,
          'updated_at': created
        }
      ],
      'bills': [
        {
          'id': 'b',
          'wholesaler_id': 'w',
          'customer_name': 'Remote wholesaler',
          'customer_type': 'wholesaler',
          'created_at': created,
          'updated_at': created,
          'subtotal': 10000,
          'total': 10000,
          'paid': 3000,
          'due': 7000,
        }
      ],
      'bill_items': [
        {
          'id': 'i',
          'bill_id': 'b',
          'bangle_id': 'g',
          'sets': 1,
          'price': 10000,
          'created_at': created,
          'updated_at': created,
        }
      ],
      'payments': [
        {
          'id': 'b',
          'bill_id': 'b',
          'wholesaler_id': 'w',
          'amount': 3000,
          'mode': 'cash',
          'paid_on': created,
          'created_at': created,
          'updated_at': created
        },
        {
          'id': 'p',
          'bill_id': 'b',
          'wholesaler_id': 'w',
          'amount': 4000,
          'mode': 'online',
          'paid_on': paid,
          'collection_at': created,
          'created_at': paid,
          'updated_at': paid
        },
      ],
    };
    final requests = <(String, String?)>[];
    final uploads = <Map<String, dynamic>>[];
    var rejectPaymentRead = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'anon-key');
    final subscription = server.listen((request) async {
      final table = request.uri.pathSegments.last;
      request.response.headers.contentType = ContentType.json;
      if (request.method == 'GET') {
        final params = request.uri.queryParameters;
        final id = params['id']?.substring(3);
        final cursor = params['updated_at']?.substring(4);
        requests.add((table, cursor));
        if (table == 'payments' && rejectPaymentRead && id == null) {
          request.response.statusCode = HttpStatus.forbidden;
          request.response
              .write(jsonEncode({'code': '42501', 'message': 'denied'}));
        } else {
          request.response.write(jsonEncode([
            for (final row in rows[table] ?? <Map<String, dynamic>>[])
              if ((id == null || row['id'] == id) &&
                  (cursor == null ||
                      (row['updated_at'] as String).compareTo(cursor) >= 0))
                row,
          ]));
        }
      } else {
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        final row =
            Map<String, dynamic>.from(body is List ? body.single : body);
        uploads.add(row);
        request.response.statusCode = HttpStatus.created;
      }
      await request.response.close();
    });
    addTearDown(() async {
      await subscription.cancel();
      await server.close(force: true);
      await db.close();
      await databaseFactory.deleteDatabase(path);
    });

    // The bill item must retry until its existing stock parent has arrived.
    final initial = SyncResult();
    await service.pullBillingTables(client, db, initial);
    expect((await db.query('wholesalers')).single['opening_due'], 0);
    rows['wholesalers']!.single['opening_due'] = 125.75;
    expect(initial.warnings.single, contains('bill_items'));
    expect((await db.query('sync_state')).map((row) => row['table_name']),
        unorderedEquals(['wholesalers', 'bills', 'payments']));
    rows['bangles'] = [
      {'id': 'g', 'deleted_at': paid},
    ];
    final imported = SyncResult();
    await service.pullBillingTables(client, db, imported);
    expect(imported.errors, isEmpty);
    expect(imported.warnings, isEmpty);
    expect(await db.query('local_bill_items'), hasLength(1));
    expect(
      (await db.query('payments', where: 'remote_id = ?', whereArgs: ['p']))
          .single['collection_at'],
      DateTime.parse(created).millisecondsSinceEpoch,
    );
    expect((await db.query('bangles')).single['is_deleted'], 1);
    final bills = await db.query('local_bills');
    final billId = bills.single['id'] as int;
    final wholesalers = await db.query('wholesalers');
    expect(wholesalers.single['opening_due'], 125.75);
    expect(jsonDecode(wholesalers.single['collection_schedule'] as String),
        {'amount': 5000, 'frequency': 'weekly'});
    final totals = (await DbHelper.instance.getWholesalerTotals(wholesalers))
        .values
        .single;
    expect(totals.paid, 7000);
    expect(totals.due, 3125.75);
    expect((await BillingRepository().getBill(billId))!['due_amount'], 3000);
    final income = calculateIncomeTotals(
        payments: await DbHelper.instance.getIncomePayments(),
        selected: DateTime(2026, 12, 15),
        period: IncomePeriod.day);
    expect(income.online, 4000);
    expect(income.cash, 0);
    final daily = await DbHelper.instance
        .getIncomeTotals(DateTime(2026, 12, 15), IncomePeriod.day);
    expect(daily.online, income.online);
    expect(daily.cash, income.cash);
    final unchanged = SyncResult();
    await service.pullBillingTables(client, db, unchanged);
    expect(unchanged.received, 0);
    expect(unchanged.changedTables, isEmpty);
    expect(requests, contains(('payments', '2026-12-15T05:58:00.000Z')));

    await db.update('wholesalers', {'name': 'Local edit', 'is_dirty': 1});
    rows['wholesalers']!
        .single
        .addAll({'name': 'Remote edit', 'updated_at': deleted});
    rows['payments']!
        .last
        .addAll({'deleted_at': deleted, 'updated_at': deleted});
    rejectPaymentRead = true;
    final failed = SyncResult();
    await service.pullBillingTables(client, db, failed);
    expect(failed.errors.single, contains('42501'));
    expect(
        (await db.query('sync_state', where: "table_name = 'payments'"))
            .single['last_synced_at'],
        DateTime.parse(paid).millisecondsSinceEpoch);
    rejectPaymentRead = false;
    await service.pullBillingTables(client, db, SyncResult());
    expect((await db.query('wholesalers')).single['name'], 'Local edit');
    expect(
        (await db.query('payments', where: "remote_id = 'p'"))
            .single['is_deleted'],
        1);
    expect(
        (await DbHelper.instance.getIncomePayments()).single['amount'], 3000);
    expect((await BillingRepository().getBill(billId))!['due_amount'], 7000);

    await db.update('local_bills', {
      'deleted_at': DateTime.parse(deleted).millisecondsSinceEpoch,
      'updated_at': DateTime.parse(deleted).millisecondsSinceEpoch,
      'is_deleted': 1,
      'is_dirty': 1,
    });
    final uploaded = SyncResult();
    await service.pushBillingTables(client, db, uploaded);
    expect(uploaded.errors, isEmpty);
    expect(
        uploads.singleWhere((row) => row['id'] == 'b')['deleted_at'], deleted);
    expect(await DbHelper.instance.getIncomePayments(), isEmpty);
  });
}
