import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../services/billing_calculations.dart';
import '../../sync/sync_reload_mixin.dart';

class AdminIncomeScreen extends StatefulWidget {
  const AdminIncomeScreen({super.key, this.active = true});

  final bool active;

  @override
  State<AdminIncomeScreen> createState() => _AdminIncomeScreenState();
}

class _AdminIncomeScreenState extends State<AdminIncomeScreen>
    with SyncAndReloadMixin<AdminIncomeScreen> {
  static const _tabs = ['Day', 'Month', 'Year'];
  int _tabIndex = 0;

  DateTime _selectedDay = kolkataDate(DateTime.now());
  DateTime _selectedMonth = kolkataDate(DateTime.now());
  DateTime _selectedYear = kolkataDate(DateTime.now());

  IncomeTotals _totals = const IncomeTotals(online: 0, cash: 0);
  int _request = 0;
  double _outstandingDue = 0;
  int _outstandingCount = 0;
  List<Map<String, Object?>> _transactions = [];

  bool _loading = true;

  @override
  Set<String> get syncTables =>
      const {'wholesalers', 'local_bills', 'payments'};

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant AdminIncomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final request = ++_request;
    try {
      final date = _selectedDate;
      final period = _period;
      final totals = await DbHelper.instance.getIncomeTotals(date, period);
      final outstanding =
          await DbHelper.instance.getOutstandingWholesalerSummary();
      final transactions =
          await DbHelper.instance.getIncomeTransactions(date, period);
      if (!mounted || request != _request) return;
      _totals = totals;
      _outstandingDue = outstanding.due;
      _outstandingCount = outstanding.count;
      _transactions = transactions;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _loading = false);
      snack('Could not load income: $e', error: true);
    }
  }

  String _formatMoney(double value) => formatIndianMoney(value);

  String _formatDateLabel(DateTime d) => DateFormat('dd MMM yyyy').format(d);

  String _formatMonthLabel(DateTime d) => DateFormat('MMMM yyyy').format(d);

  String _formatYearLabel(DateTime d) => d.year.toString();

  DateTime get _selectedDate => switch (_tabIndex) {
        0 => _selectedDay,
        1 => _selectedMonth,
        _ => _selectedYear,
      };

  IncomePeriod get _period => switch (_tabIndex) {
        0 => IncomePeriod.day,
        1 => IncomePeriod.month,
        _ => IncomePeriod.year,
      };

  Future<void> _pickDate({required bool isMonth, required bool isYear}) async {
    final DateTime? picked;
    if (isYear) {
      picked = await showDialog<DateTime>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Select year'),
          content: SizedBox(
              height: 240,
              width: 300,
              child: YearPicker(
                firstDate: DateTime(2020),
                lastDate: DateTime(2030, 12, 31),
                selectedDate: _selectedYear,
                onChanged: (value) => Navigator.pop(context, value),
              )),
        ),
      );
    } else if (isMonth) {
      var year = _selectedMonth.year;
      picked = await showDialog<DateTime>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setPickerState) => AlertDialog(
            scrollable: true,
            title: const Text('Select month'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              STSelectField<int>(
                value: year,
                items: [
                  for (var y = 2020; y <= 2030; y++)
                    DropdownMenuItem(value: y, child: Text('$y'))
                ],
                onChanged: (value) {
                  if (value != null) setPickerState(() => year = value);
                },
              ),
              const SizedBox(height: STTokens.space8),
              Wrap(spacing: 8, children: [
                for (var month = 1; month <= 12; month++)
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, DateTime(year, month)),
                    child: Text(DateFormat.MMM().format(DateTime(year, month))),
                  ),
              ]),
            ]),
          ),
        ),
      );
    } else {
      picked = await showDatePicker(
        context: context,
        initialDate: _selectedDay,
        firstDate: DateTime(2020),
        lastDate: DateTime(2030, 12, 31),
      );
    }
    final date = picked;
    if (!mounted || date == null) return;
    setState(() {
      _loading = true;
      if (isYear) {
        _selectedYear = DateTime(date.year);
      } else if (isMonth) {
        _selectedMonth = DateTime(date.year, date.month);
      } else {
        _selectedDay = date;
      }
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final total = _totals.total;
    final online = _totals.online;
    final cash = _totals.cash;
    final label = switch (_tabIndex) {
      0 => _formatDateLabel(_selectedDay),
      1 => _formatMonthLabel(_selectedMonth),
      _ => _formatYearLabel(_selectedYear),
    };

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
                title: 'Income',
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
                STTokens.space24,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    STSegmented(
                      options: _tabs,
                      index: _tabIndex,
                      onChanged: (i) {
                        setState(() {
                          _tabIndex = i;
                          _loading = true;
                        });
                        _load();
                      },
                    ),
                    const SizedBox(height: STTokens.space16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(
                          isMonth: _tabIndex == 1,
                          isYear: _tabIndex == 2,
                        ),
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(label, textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(height: STTokens.space20),
                    if (_loading)
                      const STLoading()
                    else ...[
                      SizedBox(
                          width: double.infinity,
                          child: STCard(
                              child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Total received',
                                  style: TextStyle(color: STTokens.inkSoft)),
                              Text(_formatMoney(total),
                                  style: const TextStyle(
                                    color: STTokens.primary,
                                    fontFamily: STTokens.amountFont,
                                    fontWeight: STTokens.boldWeight,
                                    fontSize: 36,
                                    fontFeatures: STTokens.numberFeatures,
                                  )),
                            ],
                          ))),
                      const SizedBox(height: STTokens.space12),
                      Row(children: [
                        Expanded(child: _amountCard('Cash', cash)),
                        const SizedBox(width: STTokens.space12),
                        Expanded(child: _amountCard('Online', online)),
                      ]),
                      const SizedBox(height: STTokens.space12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(STTokens.space16),
                        decoration: BoxDecoration(
                            color: STTokens.dangerTint,
                            borderRadius:
                                BorderRadius.circular(STTokens.radiusLg)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text('Outstanding due'),
                                  STBadge(
                                      label: '$_outstandingCount wholesalers',
                                      tone: STBadgeTone.danger),
                                ],
                              ),
                              Text(
                                  _outstandingDue == 0
                                      ? 'No due'
                                      : _formatMoney(_outstandingDue),
                                  style: const TextStyle(
                                      color: STTokens.danger,
                                      fontSize: 22,
                                      fontWeight: STTokens.boldWeight,
                                      fontFeatures: STTokens.numberFeatures)),
                            ]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!_loading)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList.builder(
                  itemCount:
                      _transactions.isEmpty ? 2 : _transactions.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final today = kolkataDate(DateTime.now());
                      final isToday = _period == IncomePeriod.day &&
                          _selectedDay.year == today.year &&
                          _selectedDay.month == today.month &&
                          _selectedDay.day == today.day;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: STTokens.space8),
                        child: STSectionLabel(isToday ? 'Today' : label),
                      );
                    }
                    if (_transactions.isEmpty) {
                      return const STEmptyState(
                        icon: Icons.attach_money_outlined,
                        title: 'No income for this period',
                        subtitle:
                            'Recorded bill and payment amounts will appear here.',
                      );
                    }
                    final payment = _transactions[index - 1];
                    final bill = payment['bill_id'];
                    final mode =
                        payment['mode'] == 'online' ? 'Online' : 'Cash';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: STTokens.space8),
                      child: STCard(
                          child: Row(children: [
                        Expanded(
                            child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(payment['customer'] as String? ?? 'Customer',
                                style: const TextStyle(
                                    fontWeight: STTokens.mediumWeight)),
                            Text(
                                bill == null
                                    ? 'Payment · $mode'
                                    : 'Bill #$bill · $mode',
                                style: const TextStyle(
                                    color: STTokens.inkSoft,
                                    fontSize: STTokens.stockSubtitleSize)),
                            Text(
                                DateFormat('dd/MM/yyyy').format(kolkataDate(
                                    DateTime.fromMillisecondsSinceEpoch(
                                        payment['paid_on'] as int,
                                        isUtc: true))),
                                style: const TextStyle(
                                    color: STTokens.inkSoft,
                                    fontSize: STTokens.stockSubtitleSize)),
                            if (payment['variants'] case final String variants)
                              Text(variants,
                                  style: const TextStyle(
                                    color: STTokens.inkSoft,
                                    fontSize: STTokens.stockSubtitleSize,
                                  )),
                          ],
                        )),
                        const SizedBox(width: STTokens.space8),
                        Flexible(
                            child: Text(
                                _formatMoney(
                                    (payment['amount'] as num).toDouble()),
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                    fontWeight: STTokens.boldWeight,
                                    fontFeatures: STTokens.numberFeatures))),
                      ])),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _amountCard(String label, double value) => STCard(
        padding: const EdgeInsets.all(STTokens.space12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: STTokens.inkSoft)),
          Text(_formatMoney(value),
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: STTokens.boldWeight,
                  fontFeatures: STTokens.numberFeatures)),
        ]),
      );
}
