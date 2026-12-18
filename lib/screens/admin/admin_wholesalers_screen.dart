import 'dart:async';
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../utils/amount_entry.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../services/billing_calculations.dart';
import '../../services/phone_number.dart';
import '../../services/wholesaler_reminders.dart';
import '../../sync/sync_reload_mixin.dart';
import 'bill_history_screen.dart';

class AdminWholesalersScreen extends StatefulWidget {
  const AdminWholesalersScreen(
      {super.key, this.active = true, this.reminderTarget});

  final bool active;
  final ValueNotifier<int?>? reminderTarget;

  @override
  State<AdminWholesalersScreen> createState() => _AdminWholesalersScreenState();
}

class _AdminWholesalersScreenState extends State<AdminWholesalersScreen>
    with SyncAndReloadMixin<AdminWholesalersScreen> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;

  List<Map<String, Object?>> _wholesalers = [];
  List<Map<String, Object?>> _filtered = [];
  Map<int, WholesalerTotals> _totals = {};
  bool _loading = true;
  bool _overdueOnly = false;
  Set<int> _overdueBillCustomers = {};
  Map<int, Map<String, Object?>> _reminders = {};

  String _search = '';

  @override
  Set<String> get syncTables =>
      const {'wholesalers', 'local_bills', 'payments'};

  @override
  void initState() {
    super.initState();
    widget.reminderTarget?.addListener(_openReminderTarget);
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminWholesalersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    widget.reminderTarget?.removeListener(_openReminderTarget);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final db = await DbHelper.instance.db;
      final rows = await db.query(
        'wholesalers',
        where: 'deleted_at IS NULL',
        orderBy: 'name COLLATE NOCASE',
      );
      if (!mounted) return;
      _wholesalers = rows;
      final totals = await DbHelper.instance.getWholesalerTotals(rows);
      final reminders = await db.query('wholesaler_reminders');
      final overdueBills = await db.rawQuery('''
        SELECT DISTINCT b.wholesaler_id FROM local_bills b
        WHERE b.deleted_at IS NULL AND b.wholesaler_id IS NOT NULL
          AND b.will_pay_on < ? AND ROUND(b.total - COALESCE((
            SELECT SUM(p.amount) FROM payments p
            WHERE p.bill_id = b.id AND p.deleted_at IS NULL
          ), 0), 2) > 0
      ''', [kolkataMidnight(kolkataDate(DateTime.now()))]);
      if (!mounted) return;
      _totals = totals;
      _overdueBillCustomers = {
        for (final row in overdueBills) row['wholesaler_id'] as int,
      };
      _reminders = {
        for (final row in reminders) row['wholesaler_id'] as int: row
      };
      _applySearch();
      setState(() => _loading = false);
      _openReminderTarget();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      snack('Could not load wholesalers: $e', error: true);
    }
  }

  void _applySearch() {
    _filtered = _wholesalers.where((w) {
      final name = (w['name'] as String?)?.toLowerCase() ?? '';
      final firm = (w['firm_name'] as String?)?.toLowerCase() ?? '';
      return (name.contains(_search) || firm.contains(_search)) &&
          (!_overdueOnly ||
              _isOverdue(w, _totals[w['id']]!) ||
              (_totals[w['id']]!.due > 0 &&
                  _overdueBillCustomers.contains(w['id'])));
    }).toList();
  }

  void _onSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _search = value.trim();
        _applySearch();
      });
    });
  }

  String _formatMoney(double value) => formatIndianMoney(value);

  String _formatDate(int? ms) {
    if (ms == null) return '';
    return DateFormat('dd MMM yyyy')
        .format(DateTime.fromMillisecondsSinceEpoch(ms));
  }

  bool _isOverdue(Map<String, Object?> w, WholesalerTotals t) =>
      isWholesalerOverdue(
        expectedPayDate: w['expected_pay_date'] as int?,
        due: t.due,
      );

  Future<void> _openAddEdit([Map<String, Object?>? w]) async {
    double? due;
    if (w != null) {
      try {
        due = (await DbHelper.instance.getWholesalerTotals([w]))[w['id']]?.due;
        if (due == null) throw StateError('Wholesaler not found.');
      } catch (error) {
        if (mounted) snack('Could not load balance: $error', error: true);
        return;
      }
      if (!mounted) return;
    }
    final saved = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: STTokens.sheetMotion(context),
      builder: (_) => _WholesalerEditSheet(wholesaler: w, due: due),
    );
    if (saved == null || !mounted) return;
    if (w == null) {
      await _createWholesaler(saved);
    } else {
      await _updateWholesaler(w['id'] as int, saved);
    }
  }

  Future<void> _createWholesaler(Map<String, Object?> data) async {
    try {
      await DbHelper.instance.saveWholesaler(
        name: data['name'] as String,
        firmName: data['firm_name'] as String?,
        gstNo: data['gst_no'] as String?,
        phone: data['phone'] as String?,
        address: data['address'] as String?,
        expectedPayDate: data['expected_pay_date'] as int?,
        openingDue: data['opening_due'] as double,
      );
      if (!mounted) return;
      await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not save wholesaler: $error', error: true);
    }
  }

  Future<void> _updateWholesaler(int id, Map<String, Object?> data) async {
    try {
      await DbHelper.instance.updateWholesalerContact(
        id,
        phone: data['phone'] as String?,
        address: data['address'] as String?,
        expectedPayDate: data['expected_pay_date'] as int?,
      );
      if (!mounted) return;
      await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not update wholesaler: $error', error: true);
    }
  }

  Future<void> _deleteWholesaler(Map<String, Object?> w) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete wholesaler?'),
        content: Text('Remove ${w['name']} from the wholesaler list?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final id = w['id'] as int;
    final name = w['name'] as String?;
    final db = await DbHelper.instance.db;
    final deletedAt = DateTime.now().millisecondsSinceEpoch;
    try {
      await db.update(
        'wholesalers',
        {
          'deleted_at': deletedAt,
          'is_deleted': 1,
          'updated_at': deletedAt,
          'is_dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (!mounted) return;
      await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not delete wholesaler: $error', error: true);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted $name'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await db.update(
                  'wholesalers',
                  {
                    'deleted_at': null,
                    'is_deleted': 0,
                    'updated_at': DateTime.now().millisecondsSinceEpoch,
                    'is_dirty': 1,
                  },
                  where: 'id = ?',
                  whereArgs: [id],
                );
                if (!mounted) return;
                await syncAndReload(_load, waitForCurrent: true);
              } catch (error) {
                if (mounted) {
                  snack('Could not restore wholesaler: $error', error: true);
                }
              }
            },
          ),
          duration: const Duration(seconds: 5),
        ),
      );
  }

  Future<void> _recordPayment(Map<String, Object?> w,
      {int? collectionAt,
      double? suggestedAmount,
      double? collectionExpected}) async {
    try {
      final bills =
          await DbHelper.instance.getOutstandingWholesalerBills(w['id'] as int);
      final totals = await DbHelper.instance.getWholesalerTotals([w]);
      if (!mounted) return;
      final result = await showModalBottomSheet<Map<String, Object?>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        sheetAnimationStyle: STTokens.sheetMotion(context),
        builder: (_) => _RecordPaymentSheet(
            bills: bills,
            due: totals[w['id']]!.due,
            suggestedAmount: suggestedAmount),
      );
      if (result == null || !mounted) return;
      await DbHelper.instance.recordWholesalerPayment(
        wholesalerId: w['id'] as int,
        billId: result['bill_id'] as int?,
        amount: result['amount'] as double,
        mode: result['mode'] as String,
        paidOn: result['paid_on'] as int,
        note: result['note'] as String?,
        collectionAt: collectionAt,
        collectionExpected: collectionExpected,
      );
      await refreshWholesalerReminders();
      if (!mounted) return;
      await syncAndReload(_load, waitForCurrent: true);
    } catch (error) {
      if (mounted) snack('Could not record payment: $error', error: true);
    }
  }

  void _openReminderTarget() {
    final target = widget.reminderTarget;
    if (_loading || !widget.active || target?.value == null) return;
    final id = target!.value!.abs();
    final dueNotification = target.value! < 0;
    target.value = null;
    final matches = _wholesalers.where((row) => row['id'] == id);
    if (matches.isNotEmpty) {
      unawaited(dueNotification
          ? _recordPayment(matches.first)
          : _openCollections(matches.first));
    }
  }

  Future<void> _saveReminder(int id, Map<String, Object?> changes) async {
    final db = await DbHelper.instance.db;
    await db.transaction((txn) async {
      await txn.rawInsert(
          'INSERT OR IGNORE INTO wholesaler_reminders(wholesaler_id) VALUES (?)',
          [id]);
      await txn.update('wholesaler_reminders', changes,
          where: 'wholesaler_id = ?', whereArgs: [id]);
    });
    await _load();
    await refreshWholesalerReminders();
  }

  Future<void> _toggleDueReminder(int id, bool enabled) async {
    try {
      if (enabled && !await requestReminderPermission()) {
        if (mounted) {
          snack('Allow notifications in Android settings to receive alerts.');
        }
      }
      await _saveReminder(id, {'due_alerts': enabled ? 1 : 0});
    } catch (_) {
      if (mounted) snack('Could not update due reminders.', error: true);
    }
  }

  Future<void> _saveCollectionSchedule(
      int id, Map<String, Object?> changes) async {
    final db = await DbHelper.instance.db;
    await db.transaction((txn) async {
      final row = (await txn.query('wholesalers',
              where: 'id = ? AND deleted_at IS NULL', whereArgs: [id]))
          .single;
      final schedule = readCollectionSchedule(row['collection_schedule']);
      if (changes.containsKey('starts_at')) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final history =
            Map<String, Object?>.from(schedule['history'] as Map? ?? const {});
        for (final at
            in collectionOccurrences(schedule).where((at) => at <= now)) {
          history.putIfAbsent('$at', () => schedule['amount']);
        }
        schedule['history'] = history;
      }
      schedule.addAll(changes);
      await txn.update(
          'wholesalers',
          {
            'collection_schedule': jsonEncode(schedule),
            'is_dirty': 1,
            'updated_at': DateTime.now().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [id]);
    });
    await refreshWholesalerReminders();
    if (mounted) await syncAndReload(_load, waitForCurrent: true);
  }

  Future<void> _openCollections(Map<String, Object?> w) async {
    final id = w['id'] as int;
    try {
      final db = await DbHelper.instance.db;
      final settings = readCollectionSchedule(w['collection_schedule']);
      final expected = (settings['amount'] as num?)?.toDouble() ?? 0;
      final missed = (settings['missed'] as List? ?? const []).cast<int>();
      final prior =
          Map<String, Object?>.from(settings['history'] as Map? ?? const {});
      double target(int at) => (prior['$at'] as num?)?.toDouble() ?? expected;
      final now = DateTime.now().millisecondsSinceEpoch;
      final dates = collectionOccurrences(settings).toList();
      final paidRows = await db.rawQuery('''
        SELECT collection_at, SUM(amount) AS paid FROM payments
        WHERE wholesaler_id = ? AND collection_at IS NOT NULL AND deleted_at IS NULL
        GROUP BY collection_at
      ''', [id]);
      final received = {
        for (final row in paidRows)
          row['collection_at'] as int: (row['paid'] as num).toDouble()
      };
      final states = {
        for (final row in await db.query('wholesaler_collections',
            where: 'wholesaler_id = ?', whereArgs: [id]))
          row['scheduled_at'] as int: row
      };
      final history = {
        ...dates.where((at) => at <= now),
        ...received.keys,
        ...states.keys,
        ...missed,
        ...prior.keys.map(int.parse),
      }.toList()
        ..sort((a, b) => b.compareTo(a));
      final upcoming = dates.where((at) => at > now).take(1);
      if (!mounted) return;
      final choice = await showModalBottomSheet<(String, int)>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => _WholesalerSheet(
          title: w['name'] as String,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Collection schedule',
                  style: Theme.of(sheetContext).textTheme.titleMedium),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _reminders[id]?['collection_alerts'] == 1,
                title: const Text('Collection alerts on this phone'),
                onChanged: (enabled) =>
                    Navigator.pop(sheetContext, ('alerts', enabled ? 1 : 0)),
              ),
              if (dates.isEmpty)
                const Text('No recurring collection scheduled.'),
              for (final at in [...upcoming, ...history.take(12)])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(DateFormat('dd MMM yyyy, h:mm a').format(
                      kolkataDate(DateTime.fromMillisecondsSinceEpoch(at)))),
                  subtitle: Text([
                    if (target(at) > 0) '${_formatMoney(target(at))} expected',
                    if (received.containsKey(at))
                      '${_formatMoney(received[at]!)} received',
                    if (target(at) > 0 &&
                        (received[at] ?? 0) >= target(at) - .005)
                      'Received'
                    else if (missed.contains(at))
                      'Not received'
                    else if (received.containsKey(at))
                      '${_formatMoney((target(at) - received[at]!).clamp(0, double.infinity).toDouble())} remaining'
                    else if (states[at]?['snoozed_until'] != null)
                      'Reminder postponed'
                    else
                      (at > now ? 'Upcoming' : 'Awaiting payment'),
                  ].join(' · ')),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Collection actions',
                    onSelected: (action) =>
                        Navigator.pop(sheetContext, (action, at)),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'payment', child: Text('Record payment')),
                      PopupMenuItem(
                          value: 'missed', child: Text('Mark not received')),
                      PopupMenuItem(
                          value: 'snooze', child: Text('Remind me tomorrow')),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Close')),
            FilledButton(
              onPressed: () => Navigator.pop(sheetContext, ('edit', 0)),
              child: Text(dates.isEmpty ? 'Set schedule' : 'Edit schedule'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final (action, at) = choice;
      if (action == 'edit') {
        final changes = await showModalBottomSheet<Map<String, Object?>>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => _CollectionSettingsSheet(settings: settings),
        );
        if (changes != null) {
          if (changes['starts_at'] != null && settings['starts_at'] == null) {
            final allowed = await requestReminderPermission();
            await _saveReminder(id, {'collection_alerts': allowed ? 1 : 0});
          }
          await _saveCollectionSchedule(id, changes);
        }
      } else if (action == 'payment') {
        final balance = target(at) - (received[at] ?? 0);
        await _recordPayment(w,
            collectionAt: at,
            suggestedAmount: balance > 0 ? balance : null,
            collectionExpected: target(at));
      } else if (action == 'alerts') {
        if (at == 0 || await requestReminderPermission()) {
          await _saveReminder(id, {'collection_alerts': at});
        } else if (mounted) {
          snack('Allow notifications in Android settings to receive alerts.');
        }
      } else if (action == 'missed') {
        await _saveCollectionSchedule(id, {
          'missed': {...missed, at}.toList()
        });
      } else {
        await db.rawInsert('''
          INSERT INTO wholesaler_collections(wholesaler_id, scheduled_at, snoozed_until)
          VALUES (?, ?, ?)
          ON CONFLICT(wholesaler_id, scheduled_at) DO UPDATE SET
            snoozed_until = excluded.snoozed_until
        ''', [id, at, now + const Duration(days: 1).inMilliseconds]);
        await refreshWholesalerReminders();
      }
    } catch (_) {
      if (mounted) {
        snack('Could not update the collection schedule.', error: true);
      }
    }
  }

  Future<void> _pickExpectedPayDate(Map<String, Object?> w) async {
    final existing = w['expected_pay_date'] as int?;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: existing == null
          ? now
          : DateTime.fromMillisecondsSinceEpoch(existing),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 20),
    );
    if (picked == null || !mounted) return;
    try {
      await DbHelper.instance.setWholesalerExpectedPayDate(
        wholesalerId: w['id'] as int,
        expectedPayDate: DateTime(
          picked.year,
          picked.month,
          picked.day,
        ).millisecondsSinceEpoch,
      );
      if (!mounted) return;
      await syncAndReload(_load, waitForCurrent: true);
    } catch (e) {
      if (mounted) snack('Could not update expected pay date: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: STTokens.bg,
      body: RefreshIndicator(
        onRefresh: () => refreshLocalThenSync(_load),
        color: STTokens.primary,
        backgroundColor: STTokens.surface,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: STHeader(
                eyebrow: 'Admin',
                title: 'Wholesalers',
                actions: [
                  STHeaderAction(
                    icon: syncing ? Icons.sync : Icons.sync_rounded,
                    tooltip: syncing ? 'Syncing' : 'Sync now',
                    onPressed: syncing ? () {} : () => syncAndReload(_load),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                STTokens.space16,
                STTokens.space16,
                STTokens.space16,
                STTokens.space32 * 3,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Row(
                    children: [
                      Expanded(
                          child: STSearchField(
                        controller: _searchController,
                        hint: 'Search wholesaler...',
                        onChanged: _onSearchChanged,
                      )),
                      const SizedBox(width: STTokens.space8),
                      SizedBox.square(
                        dimension: 48,
                        child: IconButton.filled(
                          tooltip: 'Add wholesaler',
                          onPressed: _openAddEdit,
                          icon: const Icon(Icons.add),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Text('Overdue'),
                      selected: _overdueOnly,
                      onSelected: (value) => setState(() {
                        _overdueOnly = value;
                        _applySearch();
                      }),
                    ),
                  ),
                  const SizedBox(height: STTokens.space16),
                  if (_loading)
                    const STLoading()
                  else if (_filtered.isEmpty)
                    const STEmptyState(
                      icon: Icons.store_outlined,
                      title: 'No wholesalers',
                      subtitle: 'Add your first wholesaler to get started.',
                    )
                  else
                    ..._filtered.map((w) {
                      final wid = w['id'] as int;
                      final t = _totals[wid] ??
                          const WholesalerTotals(paid: 0, due: 0);
                      return _wholesalerCard(w, t);
                    }),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPaymentHistory(Map<String, Object?> wholesaler) async {
    try {
      final db = await DbHelper.instance.db;
      final payments = await db.rawQuery('''
        SELECT p.amount, p.mode, p.paid_on, p.bill_id
        FROM payments p
        LEFT JOIN local_bills b ON b.id = p.bill_id
        WHERE p.wholesaler_id = ? AND p.deleted_at IS NULL
          AND (p.bill_id IS NULL OR (b.id IS NOT NULL AND b.deleted_at IS NULL))
        ORDER BY p.paid_on DESC, p.id DESC
      ''', [wholesaler['id']]);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        sheetAnimationStyle: STTokens.sheetMotion(context),
        builder: (context) => _WholesalerSheet(
          title: 'Payment history',
          body: payments.isEmpty
              ? const STEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No payments yet',
                  subtitle: 'Recorded payments will appear here.')
              : Column(
                  children: [
                    for (final payment in payments)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_formatMoney(
                            (payment['amount'] as num).toDouble())),
                        subtitle: Text([
                          _formatDate(payment['paid_on'] as int?),
                          payment['mode'] == 'online' ? 'Online' : 'Cash',
                          if (payment['bill_id'] case final bill?)
                            'Bill #$bill',
                        ].join(' · ')),
                      ),
                  ],
                ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'))
          ],
        ),
      );
    } catch (error) {
      if (mounted) snack('Could not load payments: $error', error: true);
    }
  }

  Widget _wholesalerCard(
      Map<String, Object?> wholesaler, WholesalerTotals totals) {
    final id = wholesaler['id'] as int;
    final dueAlerts = _reminders[id]?['due_alerts'] == 1;
    final expectedDate = wholesaler['expected_pay_date'] as int?;
    final overdue = _isOverdue(wholesaler, totals);
    final paid = 'Paid ${_formatMoney(totals.paid)}';
    final status = totals.due <= 0
        ? 'Fully paid'
        : expectedDate == null
            ? 'Set expected pay date'
            : '${overdue ? 'Overdue since' : 'Expected'} ${_formatDate(expectedDate)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: STTokens.space12),
      child: STCard(
        onTap: () => _openAddEdit(wholesaler),
        padding: const EdgeInsets.all(STTokens.space12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                    child: Text(wholesaler['name'] as String? ?? '',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: STTokens.mediumWeight))),
                const SizedBox(width: STTokens.space8),
                if (totals.due <= 0)
                  const STBadge(label: 'Settled', tone: STBadgeTone.success)
                else
                  Flexible(
                      child: Text(_formatMoney(totals.due),
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              color: STTokens.danger,
                              fontSize: 18,
                              fontWeight: STTokens.boldWeight,
                              fontFeatures: STTokens.numberFeatures))),
              ],
            ),
            const SizedBox(height: STTokens.space4),
            if (totals.due <= 0)
              Text('$paid · $status',
                  style: const TextStyle(
                      color: STTokens.inkSoft,
                      fontSize: STTokens.stockSubtitleSize))
            else
              TextButton(
                style: TextButton.styleFrom(
                    padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                onPressed: () => _pickExpectedPayDate(wholesaler),
                child: Text('$paid · $status',
                    style: TextStyle(
                        color: overdue ? STTokens.danger : STTokens.inkSoft,
                        fontSize: STTokens.stockSubtitleSize)),
              ),
            const SizedBox(height: STTokens.space8),
            TextButton.icon(
              onPressed: () => _toggleDueReminder(id, !dueAlerts),
              icon: Icon(dueAlerts
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined),
              label: Text(dueAlerts ? 'Due reminders on' : 'Due reminders off'),
            ),
            Row(
              children: [
                Expanded(
                    child: FilledButton(
                  onPressed: () => _recordPayment(wholesaler),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  child: const Text('Record payment'),
                )),
                const SizedBox(width: STTokens.space8),
                PopupMenuButton<_WholesalerAction>(
                  tooltip: 'Wholesaler actions',
                  onSelected: (action) async {
                    switch (action) {
                      case _WholesalerAction.edit:
                        _openAddEdit(wholesaler);
                      case _WholesalerAction.bills:
                        await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => BillHistoryScreen(
                              wholesalerId: wholesaler['id'] as int),
                        ));
                        await _load();
                      case _WholesalerAction.history:
                        _showPaymentHistory(wholesaler);
                      case _WholesalerAction.delete:
                        _deleteWholesaler(wholesaler);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: _WholesalerAction.edit, child: Text('Edit')),
                    PopupMenuItem(
                        value: _WholesalerAction.bills, child: Text('Bills')),
                    PopupMenuItem(
                        value: _WholesalerAction.history,
                        child: Text('Payment history')),
                    PopupMenuItem(
                        value: _WholesalerAction.delete,
                        child: Text('Delete',
                            style: TextStyle(color: STTokens.danger))),
                  ],
                ),
              ],
            ),
            TextButton.icon(
              onPressed: () => _openCollections(wholesaler),
              icon: const Icon(Icons.schedule),
              label: const Text('Collection schedule'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _WholesalerAction { edit, bills, history, delete }

class _WholesalerSheet extends StatelessWidget {
  const _WholesalerSheet(
      {required this.title, required this.body, required this.actions});

  final String title;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: STTokens.space8),
                Flexible(
                    child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: body,
                )),
                const SizedBox(height: STTokens.space8),
                OverflowBar(
                    alignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: actions),
              ],
            ),
          ),
        ),
      );
}

class _WholesalerEditSheet extends StatefulWidget {
  final Map<String, Object?>? wholesaler;
  final double? due;
  const _WholesalerEditSheet({this.wholesaler, this.due});

  @override
  State<_WholesalerEditSheet> createState() => _WholesalerEditSheetState();
}

class _WholesalerEditSheetState extends State<_WholesalerEditSheet> {
  final _nameController = TextEditingController();
  final _firmController = TextEditingController();
  final _gstController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _openingDueController = TextEditingController();
  int? _expectedPayDate;
  String? _error;
  String? _dueError;

  bool get _isEdit => widget.wholesaler != null;

  @override
  void initState() {
    super.initState();
    if (widget.wholesaler != null) {
      final w = widget.wholesaler!;
      _nameController.text = w['name'] as String? ?? '';
      _firmController.text = w['firm_name'] as String? ?? '';
      _gstController.text = w['gst_no'] as String? ?? '';
      _phoneController.text = w['phone'] as String? ?? '';
      _addressController.text = w['address'] as String? ?? '';
      _expectedPayDate = w['expected_pay_date'] as int?;
      _openingDueController.text = (widget.due ?? 0).toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _firmController.dispose();
    _gstController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _openingDueController.dispose();
    super.dispose();
  }

  double? get _openingDue {
    final text = _openingDueController.text.trim();
    if (text.isEmpty) return 0;
    if (!RegExp(r'^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$').hasMatch(text)) {
      return null;
    }
    final value = double.tryParse(text);
    return value != null && isValidOpeningDue(value) ? value : null;
  }

  bool _validate() {
    if (!_isEdit && _openingDue == null) {
      setState(
          () => _dueError = 'Enter a valid amount with up to 2 decimal places');
      return false;
    }
    if (_nameController.text.trim().isEmpty) {
      setState(() => _error = 'Name is required');
      return false;
    }
    final phoneError = validateOptionalPhone(_phoneController.text);
    if (phoneError != null) {
      setState(() => _error = phoneError);
      return false;
    }
    final gst = _gstController.text.trim();
    if (!_isEdit && gst.isNotEmpty && gst.length != 15) {
      setState(() => _error = 'GST no. must be 15 characters');
      return false;
    }
    return true;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expectedPayDate != null
          ? DateTime.fromMillisecondsSinceEpoch(_expectedPayDate!)
          : DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null && mounted) {
      setState(() => _expectedPayDate = picked.millisecondsSinceEpoch);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _WholesalerSheet(
      title: _isEdit ? 'Edit wholesaler' : 'Add wholesaler',
      body: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Container(
                padding: const EdgeInsets.all(STTokens.space12),
                decoration: BoxDecoration(
                  color: STTokens.dangerTint,
                  borderRadius: BorderRadius.circular(STTokens.radiusMd),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: STTokens.danger,
                    fontSize: STTokens.stockSubtitleSize,
                  ),
                ),
              ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _nameController,
              readOnly: _isEdit,
              hint: 'Wholesaler name *',
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _firmController,
              readOnly: _isEdit,
              hint: 'Firm name',
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _gstController,
              readOnly: _isEdit,
              hint: 'GST no. (15 chars)',
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _phoneController,
              hint: 'Phone (10 digits)',
              phoneNumber: true,
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _addressController,
              hint: 'Address',
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            TextField(
              controller: _openingDueController,
              onTap: _isEdit ? null : () => clearZeroAmount(_openingDueController),
              readOnly: _isEdit,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Due amount (₹)',
                fillColor: _isEdit ? STTokens.tint : null,
                prefixText: '₹ ',
                errorText: _dueError,
              ),
              onChanged: (_) => setState(() => _dueError = null),
            ),
            const SizedBox(height: STTokens.space12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event),
                    label: Text(
                      _expectedPayDate == null
                          ? 'Expected pay date'
                          : DateFormat('dd MMM yyyy').format(
                              DateTime.fromMillisecondsSinceEpoch(
                                  _expectedPayDate!)),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize:
                          const Size.fromHeight(STTokens.textButtonHeight),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(STTokens.radiusMd),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_validate()) return;
            Navigator.pop(context, {
              'name': _nameController.text.trim(),
              'firm_name': _firmController.text.trim(),
              'gst_no': _gstController.text.trim(),
              'phone': _phoneController.text.trim(),
              'address': _addressController.text.trim(),
              if (!_isEdit) 'opening_due': _openingDue!,
              'expected_pay_date': _expectedPayDate,
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _CollectionSettingsSheet extends StatefulWidget {
  const _CollectionSettingsSheet({required this.settings});

  final Map<String, Object?> settings;

  @override
  State<_CollectionSettingsSheet> createState() =>
      _CollectionSettingsSheetState();
}

class _CollectionSettingsSheetState extends State<_CollectionSettingsSheet> {
  late final TextEditingController _amount;
  late CollectionFrequency _frequency;
  late DateTime _date;
  late TimeOfDay _time;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
        text: (widget.settings['amount'] as num?)?.toStringAsFixed(2));
    _frequency = CollectionFrequency.values
        .byName(widget.settings['frequency'] as String? ?? 'weekly');
    final start = widget.settings['starts_at'] as int?;
    _date = kolkataDate(start == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(start));
    _time = start == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : TimeOfDay.fromDateTime(_date);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final text = _amount.text.trim();
    final amount = double.tryParse(text);
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text) ||
        amount == null ||
        !amount.isFinite ||
        amount <= 0) {
      setState(
          () => _error = 'Enter an amount above zero with up to 2 decimals.');
      return;
    }
    Navigator.pop(context, {
      'amount': amount,
      'frequency': _frequency.name,
      'starts_at': reminderTimestamp(DateTime.utc(
          _date.year, _date.month, _date.day, _time.hour, _time.minute)),
    });
  }

  @override
  Widget build(BuildContext context) => _WholesalerSheet(
        title: 'Collection schedule',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _amount,
              onTap: () => clearZeroAmount(_amount),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: 'Expected amount',
                  prefixText: '₹ ',
                  errorText: _error),
            ),
            DropdownButtonFormField<CollectionFrequency>(
              initialValue: _frequency,
              decoration: const InputDecoration(labelText: 'Repeat'),
              items: [
                for (final frequency in CollectionFrequency.values)
                  DropdownMenuItem(
                      value: frequency,
                      child: Text(switch (frequency) {
                        CollectionFrequency.weekly => 'Weekly',
                        CollectionFrequency.monthly => 'Monthly',
                        CollectionFrequency.yearly => 'Yearly',
                      })),
              ],
              onChanged: (value) => setState(() => _frequency = value!),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Start date · ${DateFormat.yMMMd().format(_date)}'),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(DateTime.now().year + 30));
                if (mounted && picked != null) setState(() => _date = picked);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Reminder time · ${_time.format(context)} IST'),
              trailing: const Icon(Icons.schedule),
              onTap: () async {
                final picked =
                    await showTimePicker(context: context, initialTime: _time);
                if (mounted && picked != null) setState(() => _time = picked);
              },
            ),
          ],
        ),
        actions: [
          if (widget.settings['starts_at'] != null)
            TextButton(
                onPressed: () => Navigator.pop(
                    context, <String, Object?>{'starts_at': null}),
                child: const Text('Stop schedule')),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}

class _RecordPaymentSheet extends StatefulWidget {
  final List<Map<String, Object?>> bills;
  final double due;
  final double? suggestedAmount;
  const _RecordPaymentSheet(
      {required this.bills, required this.due, this.suggestedAmount});

  @override
  State<_RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<_RecordPaymentSheet> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  String _mode = defaultPaymentMode;
  int? _billId;
  int? _paidOn;
  String? _note;
  String? _error;

  @override
  void initState() {
    super.initState();
    _paidOn = DateTime.now().millisecondsSinceEpoch;
    _amountController.text = widget.suggestedAmount?.toStringAsFixed(2) ?? '';
    if (widget.bills.length == 1) {
      _billId = widget.bills.single['id'] as int;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  bool _validate() {
    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = 'Enter a valid amount');
      return false;
    }
    return true;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: kolkataDate(DateTime.fromMillisecondsSinceEpoch(_paidOn!)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null && mounted) {
      setState(() => _paidOn = kolkataMidnight(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _WholesalerSheet(
      title: 'Record payment',
      body: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.due == 0
                  ? 'No due'
                  : 'Due: ${formatIndianMoney(widget.due)}',
              style: TextStyle(
                  color: widget.due > 0 ? STTokens.danger : STTokens.success),
            ),
            if (_error != null)
              Container(
                padding: const EdgeInsets.all(STTokens.space12),
                decoration: BoxDecoration(
                  color: STTokens.dangerTint,
                  borderRadius: BorderRadius.circular(STTokens.radiusMd),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: STTokens.danger,
                    fontSize: STTokens.stockSubtitleSize,
                  ),
                ),
              ),
            const SizedBox(height: STTokens.space12),
            if (widget.bills.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                initialValue: _billId ?? 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Apply to'),
                items: [
                  const DropdownMenuItem(
                      value: 0, child: Text('Wholesaler account')),
                  for (final bill in widget.bills)
                    DropdownMenuItem(
                      value: bill['id'] as int,
                      child: Text('Bill #${bill['id']}'),
                    ),
                ],
                onChanged: (id) =>
                    setState(() => _billId = id == 0 ? null : id),
              ),
              const SizedBox(height: STTokens.space12),
            ],
            STFormField(
              controller: _amountController,
              onTap: () => clearZeroAmount(_amountController),
              hint: 'Amount',
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: STTokens.space12),
            const Text('Mode (Cash by default)',
                style: TextStyle(
                    color: STTokens.inkSoft,
                    fontSize: STTokens.sectionLabelSize)),
            const SizedBox(height: STTokens.space8),
            Row(
              children: [
                _modeChip('cash', 'Cash'),
                const SizedBox(width: STTokens.space8),
                _modeChip('online', 'Online'),
              ],
            ),
            const SizedBox(height: STTokens.space12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event),
                    label: Text(DateFormat('dd MMM yyyy').format(kolkataDate(
                        DateTime.fromMillisecondsSinceEpoch(_paidOn!)))),
                    style: OutlinedButton.styleFrom(
                      minimumSize:
                          const Size.fromHeight(STTokens.textButtonHeight),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(STTokens.radiusMd),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: STTokens.space12),
            STFormField(
              controller: _noteController,
              hint: 'Note (optional)',
              onChanged: (v) => _note = v.trim().isEmpty ? null : v.trim(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_validate()) return;
            Navigator.pop(context, {
              'amount': double.parse(_amountController.text.trim()),
              'mode': _mode,
              'paid_on': _paidOn,
              'note': _note,
              'bill_id': _billId,
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _modeChip(String mode, String label) {
    final selected = _mode == mode;
    return Expanded(
      child: STChip(
        label: label,
        selected: selected,
        dotColor: selected ? STTokens.primary : null,
        onTap: () => setState(() => _mode = mode),
      ),
    );
  }
}
