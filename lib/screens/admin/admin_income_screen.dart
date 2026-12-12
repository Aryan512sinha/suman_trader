import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../db/db_helper.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../services/bill_pdf_service.dart';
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
      final totals =
          await DbHelper.instance.getIncomeTotals(_selectedDate, _period);
      final outstandingDue =
          await DbHelper.instance.getOutstandingWholesalerDue();
      if (!mounted || request != _request) return;
      _totals = totals;
      _outstandingDue = outstandingDue;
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
    final picked = await showDatePicker(
      context: context,
      initialDate: isYear
          ? _selectedYear
          : isMonth
              ? _selectedMonth
              : _selectedDay,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _loading = true;
      if (isYear) {
        _selectedYear = DateTime(picked.year);
      } else if (isMonth) {
        _selectedMonth = DateTime(picked.year, picked.month);
      } else {
        _selectedDay = picked;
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
                    Row(
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickDate(
                              isMonth: _tabIndex == 1,
                              isYear: _tabIndex == 2,
                            ),
                            icon: const Icon(Icons.event),
                            label: Text(
                              'Select date · $label',
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(
                                  STTokens.textButtonHeight),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(STTokens.radiusMd),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: STTokens.space12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickDate(
                              isMonth: _tabIndex == 1,
                              isYear: _tabIndex == 2,
                            ),
                            icon: const Icon(Icons.calendar_month),
                            label: const Text('Calendar'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(
                                  STTokens.textButtonHeight),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(STTokens.radiusMd),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: STTokens.space20),
                    if (_loading)
                      const STLoading()
                    else if (total <= 0)
                      const STEmptyState(
                        icon: Icons.attach_money_outlined,
                        title: 'No income for this period',
                        subtitle:
                            'Recorded bill and payment amounts will appear here.',
                      )
                    else
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          STCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Total income',
                                  style: TextStyle(
                                    color: STTokens.inkSoft,
                                    fontSize: STTokens.stockSubtitleSize,
                                  ),
                                ),
                                const SizedBox(height: STTokens.space8),
                                Text(
                                  _formatMoney(total),
                                  style: const TextStyle(
                                    color: STTokens.ink,
                                    fontFamily: STTokens.headingFont,
                                    fontSize: STTokens.headerTitleSize,
                                    fontWeight: STTokens.boldWeight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: STTokens.space12),
                          Row(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              Expanded(
                                child: STStat(
                                  icon: Icons.payment,
                                  value: _formatMoney(online),
                                  label: 'Online',
                                ),
                              ),
                              const SizedBox(width: STTokens.space12),
                              Expanded(
                                child: STStat(
                                  icon: Icons.money,
                                  value: _formatMoney(cash),
                                  label: 'Cash',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    if (!_loading) ...[
                      const SizedBox(height: STTokens.space12),
                      STStat(
                        icon: Icons.receipt_long_outlined,
                        value: _outstandingDue == 0
                            ? 'No due'
                            : _formatMoney(_outstandingDue),
                        label: 'Outstanding due',
                        tone: _outstandingDue > 0
                            ? STStatTone.warning
                            : STStatTone.neutral,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
