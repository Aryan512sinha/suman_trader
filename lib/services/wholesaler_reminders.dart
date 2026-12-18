import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../db/db_helper.dart';
import 'billing_calculations.dart';

enum CollectionFrequency { weekly, monthly, yearly }

const reminderChannel = MethodChannel('suman_traders/reminders');

Map<String, Object?> readCollectionSchedule(Object? value) =>
    value is String ? Map<String, Object?>.from(jsonDecode(value) as Map) : {};

DateTime collectionDate(
    DateTime anchor, CollectionFrequency frequency, int occurrence) {
  if (frequency == CollectionFrequency.weekly) {
    return anchor.add(Duration(days: 7 * occurrence));
  }
  final month = DateTime.utc(
      anchor.year,
      anchor.month +
          occurrence * (frequency == CollectionFrequency.yearly ? 12 : 1));
  final lastDay = DateTime.utc(month.year, month.month + 1, 0).day;
  return DateTime.utc(month.year, month.month, min(anchor.day, lastDay),
      anchor.hour, anchor.minute);
}

int reminderTimestamp(DateTime calendar) =>
    kolkataMidnight(calendar) +
    Duration(hours: calendar.hour, minutes: calendar.minute).inMilliseconds;

Iterable<int> collectionOccurrences(Map<String, Object?> settings) sync* {
  final start = settings['starts_at'] as int?;
  final frequency = settings['frequency'] as String?;
  if (start == null || frequency == null) return;
  final anchor = kolkataDate(DateTime.fromMillisecondsSinceEpoch(start));
  final rule = CollectionFrequency.values.byName(frequency);
  final now = DateTime.now().millisecondsSinceEpoch;
  // Android continues the last scheduled occurrence using the original rule.
  var upcoming = 0;
  for (var index = 0; upcoming < 12; index++) {
    final at = reminderTimestamp(collectionDate(anchor, rule, index));
    if (at > now) upcoming++;
    yield at;
  }
}

Future<bool> requestReminderPermission() async {
  try {
    return await reminderChannel.invokeMethod<bool>('permission') ?? false;
  } on MissingPluginException {
    return false;
  }
}

Future<void> refreshWholesalerReminders() async {
  try {
    final helper = DbHelper.instance;
    final db = await helper.db;
    final settings = await db.rawQuery('''
      SELECT r.*, w.id, w.name, w.expected_pay_date, w.collection_schedule
      FROM wholesaler_reminders r JOIN wholesalers w ON w.id = r.wholesaler_id
      WHERE w.deleted_at IS NULL AND (r.due_alerts = 1 OR r.collection_alerts = 1)
    ''');
    final now = DateTime.now().millisecondsSinceEpoch;
    final totals = await helper
        .getWholesalerTotals(settings.where((row) => row['due_alerts'] == 1));
    final money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final alerts = <Map<String, Object>>[];
    for (final row in settings) {
      final id = row['wholesaler_id'] as int;
      final name = row['name'] as String;
      void add(String key, int at, String title, String body,
          {Map<String, Object>? repeat}) {
        if (at > now) {
          alerts.add({
            'key': key,
            'at': at,
            'title': title,
            'body': body,
            'wholesaler': key.contains(':collection:') ? id : -id,
            if (repeat != null) ...repeat,
          });
        }
      }

      if (row['due_alerts'] == 1) {
        final balance = totals[id]?.due ?? 0;
        void due(String key, int? date, double amount) {
          if (date == null || amount <= 0) return;
          final calendar =
              kolkataDate(DateTime.fromMillisecondsSinceEpoch(date));
          final day = kolkataMidnight(calendar) +
              const Duration(hours: 9).inMilliseconds;
          add('$id:$key:before', day - const Duration(days: 1).inMilliseconds,
              'Payment due tomorrow', '$name · ${money.format(amount)}');
          add('$id:$key:due', day, 'Payment due today',
              '$name · ${money.format(amount)}');
        }

        final expected = row['expected_pay_date'] as int?;
        final bills = balance > 0
            ? await helper.getOutstandingWholesalerBills(id)
            : const <Map<String, Object?>>[];
        for (final bill in bills) {
          final billDate = bill['will_pay_on'] as int?;
          if (billDate != expected) {
            due('bill:${bill['id']}', billDate,
                min(balance, (bill['remaining_due'] as num).toDouble()));
          }
        }
        due('balance', expected, balance);
      }

      if (row['collection_alerts'] != 1) continue;
      final schedule = readCollectionSchedule(row['collection_schedule']);
      final amount = (schedule['amount'] as num?)?.toDouble();
      if (amount == null) continue;
      final records = await db.query('wholesaler_collections',
          where: 'wholesaler_id = ?', whereArgs: [id]);
      final payments = await db.rawQuery('''
        SELECT collection_at, SUM(amount) AS paid FROM payments
        WHERE wholesaler_id = ? AND collection_at IS NOT NULL AND deleted_at IS NULL
        GROUP BY collection_at
      ''', [id]);
      final paid = {
        for (final p in payments) p['collection_at']: p['paid'] as num
      };
      final states = {
        for (final record in records) record['scheduled_at']: record
      };
      final missed = schedule['missed'] as List? ?? const [];
      final occurrences = collectionOccurrences(schedule).toList();
      for (final at in occurrences) {
        final remaining = amount - (paid[at] ?? 0);
        if (remaining < .005 || missed.contains(at)) continue;
        final snooze = states[at]?['snoozed_until'] as int?;
        add('$id:collection:$at', snooze ?? at, 'Collection reminder',
            '$name · ${money.format(remaining)} expected');
      }
      if (occurrences.isNotEmpty) {
        final at = occurrences.last;
        final anchor = schedule['starts_at'] as int;
        final frequency = schedule['frequency'] as String;
        final tail = alerts
            .lastIndexWhere((alert) => alert['key'] == '$id:collection:$at');
        if (tail < 0) {
          final next = reminderTimestamp(collectionDate(
              kolkataDate(DateTime.fromMillisecondsSinceEpoch(anchor)),
              CollectionFrequency.values.byName(frequency),
              occurrences.length));
          add('$id:collection:repeat', next, 'Collection reminder',
              '$name · ${money.format(amount)} expected', repeat: {
            'anchor': anchor,
            'frequency': frequency,
            'index': occurrences.length
          });
        } else {
          alerts[tail].addAll({
            'anchor': anchor,
            'frequency': frequency,
            'index': occurrences.length - 1,
            'repeatBody': '$name · ${money.format(amount)} expected',
          });
        }
      }
    }
    await reminderChannel.invokeMethod<void>('replace', alerts);
  } on MissingPluginException {
    // Notification delivery is only implemented on Android.
  } catch (error) {
    // A reminder failure must not turn a saved payment into a failed payment.
    debugPrint('[reminders] refresh failed: $error');
  }
}
