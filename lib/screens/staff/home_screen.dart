import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../state/stock_store.dart';
import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../utils/custom_options.dart';
import '../../utils/image_store.dart';
import '../../utils/stock_filters.dart';
import '../../widgets/bangle_card.dart';
import '../../widgets/stock_filter_bar.dart';
import '../../widgets/sell_sheet.dart';
import '../../state/auth_session.dart';
import '../../sync/sync_reload_mixin.dart';
import 'add_edit_screen.dart';
import '../auth/login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SyncAndReloadMixin<HomeScreen> {
  final StockStore _stock = StockStore();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchTimer;

  String _search = '';
  String _colorFilter = 'All';
  String _sizeFilter = 'All';
  String _typeFilter = kAllTypes;
  List<StockPhotoMatch>? _photoMatches;
  bool _isGrid = false;
  bool _loading = true;
  bool _didAnimateFirstLoad = false;

  // Derived values are refreshed only when data or filters change, never in build().
  List<Bangle> _visible = [];
  StockSummary _summary =
      const StockSummary(itemCount: 0, totalQuantity: 0, lowCount: 0);
  List<String> _colorOptions = const ['All'];
  List<String> _sizeOptions = const ['All'];

  @override
  void initState() {
    super.initState();
    _stock.items.addListener(_onStockChanged);
    _loadInitial();
  }

  @override
  void dispose() {
    _stock.items.removeListener(_onStockChanged);
    _searchTimer?.cancel();
    _searchController.dispose();
    _stock.dispose();
    super.dispose();
  }

  void _onStockChanged() {
    if (!mounted) return;
    final all = _stock.items.value;
    _colorOptions = [
      'All',
      ...buildOptions(kColors, all.map((b) => b.color)),
    ];
    _sizeOptions = [
      'All',
      ...buildOptions(kSizes, all.map((b) => b.size)),
    ];
    _applyFilters();
    setState(() {});
  }

  void _applyFilters() {
    _visible = filterBangles(
      _stock.items.value,
      search: _search,
      color: _colorFilter,
      size: _sizeFilter,
      type: _typeFilter,
      rankedMatches: _photoMatches,
    );
    _summary = summarize(_visible);
  }

  bool get _filtersActive =>
      _search.isNotEmpty ||
      _colorFilter != 'All' ||
      _sizeFilter != 'All' ||
      _typeFilter != kAllTypes ||
      _photoMatches != null;

  Future<void> _loadInitial() async {
    final data = await DbHelper.instance.getAll(includeEmbeddings: false);
    if (!mounted) return;
    _stock.replaceAll(data);
    setState(() => _loading = false);
    _startStaggerTimer();
  }

  void _startStaggerTimer() {
    if (_didAnimateFirstLoad || _stock.items.value.isEmpty) return;
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _didAnimateFirstLoad = true);
    });
  }

  Future<void> _openForm([Bangle? bangle]) async {
    if (bangle != null) {
      bangle = await DbHelper.instance.getStockItem(bangle.id!);
      if (bangle == null || !mounted) return;
    }
    final saved = await Navigator.push<Bangle?>(
      context,
      MaterialPageRoute(builder: (_) => AddEditScreen(bangle: bangle)),
    );
    if (saved == null || !mounted) return;
    _stock.upsert(saved);
  }

  Future<void> _sell(Bangle b) async {
    final input = await showSellSheet(context, b);
    if (input == null || !mounted) return;

    final sale = await commitStockSale(
      id: b.id!,
      availableSets: b.sets,
      availableBoxes: b.boxes,
      setsInput: input.sets.toString(),
      boxesInput: input.boxes.toString(),
    );
    if (sale == null || !mounted) return;

    final remainingSets = b.sets - sale.sets;
    final remainingBoxes = b.boxes - sale.boxes;
    HapticFeedback.lightImpact();
    _stock.setStock(
      b.id!,
      sets: remainingSets,
      boxes: remainingBoxes,
    );

    _showUndoSnack(
      'Sold ${sale.sets} sets and ${sale.boxes} boxes · $remainingSets sets and $remainingBoxes boxes left',
      () async {
        await DbHelper.instance.restoreStock(
          b.id!,
          sets: b.sets,
          boxes: b.boxes,
        );
        if (mounted) {
          _stock.setStock(b.id!, sets: b.sets, boxes: b.boxes);
        }
      },
    );
  }

  Future<void> _delete(Bangle b) async {
    final originalRow = await DbHelper.instance.getStockItem(b.id!);
    if (originalRow == null || !mounted) return;
    final original = await readIfExists(b.imagePath);
    final thumbnail = await readIfExists(thumbnailPathFor(b.imagePath));
    await DbHelper.instance.delete(b.id!);
    await deleteImageFiles(b.imagePath);
    if (!mounted) return;
    _stock.remove(b.id!);

    _showUndoSnack(
      'Deleted ${b.color} ${b.size}',
      () async {
        await restoreImageFiles(
          path: b.imagePath,
          original: original,
          thumbnail: thumbnail,
        );
        await DbHelper.instance.restore(originalRow);
        if (mounted) _stock.upsert(b);
      },
    );
  }

  void _showUndoSnack(String message, Future<void> Function() undo) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(label: 'Undo', onPressed: () => undo()),
          duration: const Duration(seconds: 5),
        ),
      );
  }

  void _onSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _search = value.trim();
        _applyFilters();
      });
    });
  }

  void _clearFilters() {
    _searchTimer?.cancel();
    _searchController.clear();
    setState(() {
      _search = '';
      _colorFilter = 'All';
      _sizeFilter = 'All';
      _typeFilter = kAllTypes;
      _photoMatches = null;
      _applyFilters();
    });
  }

  void _logout() {
    AuthSession.instance.logout();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scores = {
      for (final match in _photoMatches ?? const <StockPhotoMatch>[])
        match.bangle.id: match.score,
    };
    final hasItems = _stock.items.value.isNotEmpty;
    return Scaffold(
      backgroundColor: STTokens.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        backgroundColor: STTokens.primary,
        foregroundColor: STTokens.surface,
        icon: const Icon(Icons.add),
        label: const Text('Add stock'),
      ),
      body: SlidableAutoCloseBehavior(
        child: RefreshIndicator(
          onRefresh: () => refreshLocalThenSync(_loadInitial),
          color: STTokens.primary,
          backgroundColor: STTokens.surface,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: STHeader(
                  eyebrow: 'Staff',
                  title: 'Suman Traders',
                  actions: [
                    STHeaderAction(
                      icon: _isGrid
                          ? Icons.view_list_outlined
                          : Icons.grid_view_rounded,
                      tooltip: _isGrid ? 'Switch to list' : 'Switch to grid',
                      onPressed: () => setState(() => _isGrid = !_isGrid),
                    ),
                    STHeaderAction(
                      icon: Icons.sync,
                      tooltip: syncing ? 'Syncing' : 'Sync now',
                      onPressed:
                          syncing ? () {} : () => syncAndReload(_loadInitial),
                    ),
                    STHeaderAction(
                      icon: Icons.logout,
                      tooltip: 'Logout',
                      onPressed: _logout,
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  STTokens.space16,
                  STTokens.space16,
                  STTokens.space16,
                  STTokens.zero,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: STStat(
                          icon: Icons.inventory_2_outlined,
                          value: '${_summary.itemCount}',
                          label: 'Items',
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: STTokens.summaryStatGap),
                      Expanded(
                        child: STStat(
                          icon: Icons.layers_outlined,
                          value: '${_summary.totalQuantity}',
                          label: 'Qty',
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: STTokens.summaryStatGap),
                      Expanded(
                        child: STStat(
                          icon: Icons.warning_amber_outlined,
                          value: '${_summary.lowCount}',
                          label: 'Low',
                          compact: true,
                          tone: STStatTone.warning,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  STTokens.space16,
                  STTokens.space12,
                  STTokens.space16,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: StockFilterBar(
                    stockSnapshot: _stock.items.value,
                    type: _typeFilter,
                    matching: _photoMatches != null,
                    search: _search,
                    color: _colorFilter,
                    size: _sizeFilter,
                    onTypeChanged: (type) => setState(() {
                      _typeFilter = type;
                      _applyFilters();
                    }),
                    onMatchesChanged: (matches) => setState(() {
                      _photoMatches = matches;
                      _applyFilters();
                    }),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  STTokens.space16,
                  STTokens.space12,
                  STTokens.space16,
                  STTokens.zero,
                ),
                sliver: SliverToBoxAdapter(
                  child: STSearchField(
                    controller: _searchController,
                    hint: 'Search colour, size or note',
                    onChanged: _onSearchChanged,
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _filters()),
              if (_loading)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    STTokens.space16,
                    STTokens.space12,
                    STTokens.space16,
                    STTokens.space32 * 3,
                  ),
                  sliver: SliverList.builder(
                    itemCount: 4,
                    itemBuilder: (_, __) => const Padding(
                      padding: EdgeInsets.only(bottom: STTokens.space12),
                      child: RepaintBoundary(child: _LoadingStockCard()),
                    ),
                  ),
                )
              else if (!hasItems)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyStockState(
                    icon: Icons.inventory_2_outlined,
                    title: 'No stock yet',
                    message: 'Add your first item to see it here.',
                  ),
                )
              else if (_visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyStockState(
                    icon: Icons.search_off_outlined,
                    title: 'No matching stock',
                    message: 'Try another search or clear the filters.',
                    action: TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined),
                      label: const Text('Clear filters'),
                    ),
                  ),
                )
              else if (_isGrid)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    STTokens.space16,
                    STTokens.space12,
                    STTokens.space16,
                    STTokens.space32 * 3,
                  ),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: STTokens.stockGridMaxWidth,
                      crossAxisSpacing: STTokens.space12,
                      mainAxisSpacing: STTokens.space8,
                      mainAxisExtent: 88 +
                          MediaQuery.textScalerOf(context)
                              .scale(_photoMatches == null ? 28 : 44),
                    ),
                    itemCount: _visible.length,
                    itemBuilder: (context, index) => _tile(
                        _visible[index], index, scores[_visible[index].id]),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    STTokens.space16,
                    STTokens.space12,
                    STTokens.space16,
                    STTokens.space32 * 3,
                  ),
                  sliver: SliverList.builder(
                    itemCount: _visible.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: STTokens.space8),
                      child: _tile(
                          _visible[index], index, scores[_visible[index].id]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(Bangle bangle, int index, double? score) {
    Widget child = RepaintBoundary(
      child: KeyedSubtree(
        key: ValueKey(bangle.id),
        child: _slidableCard(bangle, score),
      ),
    );
    if (_didAnimateFirstLoad || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + (index % 8) * 30),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * STTokens.space12),
          child: child,
        ),
      ),
      child: child,
    );
  }

  Widget _filters() {
    return Padding(
      padding: const EdgeInsets.only(top: STTokens.searchToFiltersGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: STTokens.space16),
            child: STSectionLabel('Colour'),
          ),
          const SizedBox(height: STTokens.space8),
          _chipRow(_colorOptions, _colorFilter, showDots: true, onChanged: (v) {
            setState(() {
              _colorFilter = v;
              _applyFilters();
            });
          }),
          const SizedBox(height: STTokens.filterRowsGap),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: STTokens.space16),
            child: STSectionLabel('Size'),
          ),
          const SizedBox(height: STTokens.space8),
          _chipRow(_sizeOptions, _sizeFilter, onChanged: (v) {
            setState(() {
              _sizeFilter = v;
              _applyFilters();
            });
          }),
        ],
      ),
    );
  }

  Widget _chipRow(
    List<String> values,
    String selected, {
    bool showDots = false,
    required ValueChanged<String> onChanged,
  }) {
    final showClear = _filtersActive;
    return Padding(
      padding: const EdgeInsets.only(left: STTokens.space16),
      child: SizedBox(
        height: STTokens.chipHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: values.length + (showClear ? 1 : 0),
          separatorBuilder: (_, __) => const SizedBox(width: STTokens.space8),
          itemBuilder: (context, index) {
            if (showClear && index == values.length) {
              return STChip(
                label: 'Clear',
                onTap: _clearFilters,
              );
            }
            final value = values[index];
            return STChip(
              label: value,
              selected: selected == value,
              dotColor: showDots && value != 'All' ? swatchFor(value) : null,
              onTap: () => onChanged(value),
            );
          },
        ),
      ),
    );
  }

  Widget _slidableCard(Bangle b, double? score) {
    return Slidable(
      groupTag: 'bangle-stock',
      startActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.25,
        children: [
          SlidableAction(
            onPressed: b.quantity > 0 ? (_) => _sell(b) : null,
            backgroundColor: STTokens.primary,
            foregroundColor: STTokens.surface,
            icon: Icons.sell,
            label: 'Sell',
          ),
        ],
      ),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.25,
        children: [
          SlidableAction(
            onPressed: (_) => _delete(b),
            backgroundColor: STTokens.danger,
            foregroundColor: STTokens.surface,
            icon: Icons.delete_outline,
            label: 'Delete',
          ),
        ],
      ),
      child: BangleCard(
        bangle: b,
        matchScore: score,
        heroTag: 'bangle-image-${b.id ?? 'new'}',
        onTap: () => _openForm(b),
        onSell: b.sets == 0 && b.boxes == 0 ? null : () => _sell(b),
      ),
    );
  }
}

class _LoadingStockCard extends StatelessWidget {
  const _LoadingStockCard();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: STTokens.sand,
      highlightColor: STTokens.surface,
      child: STCard(
        child: Row(
          children: [
            Container(
              width: STTokens.stockPhotoSize,
              height: STTokens.stockPhotoSize,
              decoration: BoxDecoration(
                color: STTokens.surface,
                borderRadius: BorderRadius.circular(STTokens.radiusMd),
              ),
            ),
            const SizedBox(width: STTokens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: STTokens.space32 * 4,
                    height: STTokens.space4 * 3,
                    color: STTokens.surface,
                  ),
                  const SizedBox(height: STTokens.space8),
                  Container(
                    width: STTokens.space32 * 3,
                    height: STTokens.space4 * 3,
                    color: STTokens.surface,
                  ),
                  const SizedBox(height: STTokens.space8),
                  Container(
                    width: STTokens.space32 * 2,
                    height: STTokens.space4 * 3,
                    color: STTokens.surface,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStockState extends StatelessWidget {
  const _EmptyStockState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(STTokens.space16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: STTokens.headerTitleSize * 3,
              height: STTokens.headerTitleSize * 3,
              decoration: const BoxDecoration(
                color: STTokens.primaryTint,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: STTokens.headerTitleSize + STTokens.space16,
                color: STTokens.primary,
              ),
            ),
            const SizedBox(height: STTokens.space20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: STTokens.ink,
                fontSize: STTokens.stockTitleSize,
                fontWeight: STTokens.boldWeight,
              ),
            ),
            const SizedBox(height: STTokens.space8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: STTokens.inkSoft),
            ),
            if (action != null) ...[
              const SizedBox(height: STTokens.space12),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
