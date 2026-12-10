import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:material_ui/material_ui.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../state/stock_store.dart';
import '../../theme/app_theme.dart';
import '../../utils/custom_options.dart';
import '../../utils/image_store.dart';
import '../../utils/stock_filters.dart';
import '../../widgets/bangle_card.dart';
import '../../widgets/color_dot.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/sync_button.dart';
import '../../widgets/photo_viewer.dart';
import '../../widgets/sell_sheet.dart';
import '../../widgets/shimmer_card.dart';
import '../../state/auth_session.dart';
import '../../sync/sync_service.dart';
import 'add_edit_screen.dart';
import '../auth/login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const double _expandedHeight = 168;
  static const double _collapsedHeight = 64;

  final StockStore _stock = StockStore();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchTimer;

  String _search = '';
  String _colorFilter = 'All';
  String _sizeFilter = 'All';
  bool _isGrid = false;
  bool _loading = true;
  bool _didAnimateFirstLoad = false;
  bool _syncing = false;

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
    );
    _summary = summarize(_visible);
  }

  bool get _filtersActive =>
      _search.isNotEmpty || _colorFilter != 'All' || _sizeFilter != 'All';

  Future<void> _loadInitial() async {
    final data = await DbHelper.instance.getAll();
    if (!mounted) return;
    _stock.replaceAll(data);
    setState(() => _loading = false);
    _startStaggerTimer();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? const Color(0xFFB3261E) : const Color(0xFF0F4D3A),
        duration: const Duration(seconds: 5),
      ));
  }

  Future<void> _syncAndReload() async {
    setState(() => _syncing = true);
    try {
      final result = await SyncService.instance.sync();
      if (result.isOk) {
        _snack('Sync complete');
      } else {
        _snack(result.message, error: true);
      }
    } catch (e) {
      _snack('Sync failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
      await _loadInitial();
    }
  }

  void _startStaggerTimer() {
    if (_didAnimateFirstLoad || _stock.items.value.isEmpty) return;
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _didAnimateFirstLoad = true);
    });
  }

  Future<void> _openForm([Bangle? bangle]) async {
    final saved = await Navigator.push<Bangle?>(
      context,
      MaterialPageRoute(builder: (_) => AddEditScreen(bangle: bangle)),
    );
    if (saved == null || !mounted) return;
    _stock.upsert(saved);
  }

  void _openPhoto(Bangle b) {
    final tag = 'bangle-image-${b.id ?? 'new'}';
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoViewer(
          path: b.imagePath,
          heroTag: tag,
          semanticLabel: 'Zoomed ${b.color} bangle photo',
        ),
      ),
    );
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
        await DbHelper.instance.restore(b);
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
    final hasItems = _stock.items.value.isNotEmpty;
    return Scaffold(
      // One add button only: the empty state owns it when there is no stock.
      floatingActionButton: hasItems
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('Add Stock'),
            )
          : null,
      body: SlidableAutoCloseBehavior(
        child: RefreshIndicator(
          onRefresh: _syncAndReload,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              _appBar(),
              if (hasItems) ...[
                SliverToBoxAdapter(
                  child: _Summary(
                    itemCount: _summary.itemCount,
                    totalQuantity: _summary.totalQuantity,
                    lowCount: _summary.lowCount,
                  ),
                ),
                SliverToBoxAdapter(child: _filters()),
              ],
              if (_loading)
                SliverList.builder(
                  itemCount: 4,
                  itemBuilder: (_, __) => const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: RepaintBoundary(child: ShimmerCard()),
                  ),
                )
              else if (!hasItems)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    title: 'No bangles yet',
                    message:
                        'Add your first item. Photos and stock stay on this device.',
                    buttonLabel: 'Add Stock',
                    onAction: () => _openForm(),
                  ),
                )
              else if (_visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.search_off_outlined,
                    title: 'No matching bangles',
                    message: 'Try another search or clear the filters.',
                    buttonLabel: 'Clear filters',
                    buttonIcon: Icons.filter_alt_off_outlined,
                    onAction: _clearFilters,
                  ),
                )
              else if (_isGrid)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount:
                          MediaQuery.sizeOf(context).width >= 600 ? 3 : 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: _visible.length,
                    itemBuilder: (context, index) =>
                        _tile(context, _visible[index], index),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  sliver: SliverList.builder(
                    itemCount: _visible.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _tile(context, _visible[index], index),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, Bangle bangle, int index) {
    Widget child = RepaintBoundary(
      child: KeyedSubtree(
        key: ValueKey(bangle.id),
        child: _slidableCard(bangle),
      ),
    );
    if (_didAnimateFirstLoad) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + (index % 8) * 30),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 12),
          child: child,
        ),
      ),
      child: child,
    );
  }

  SliverAppBar _appBar() {
    final toggleTooltip = _isGrid ? 'Switch to list' : 'Switch to grid';
    return SliverAppBar(
      title: const Text('Bangle Stock'),
      pinned: true,
      floating: true,
      snap: true,
      expandedHeight: _expandedHeight,
      toolbarHeight: _collapsedHeight,
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          final t = ((constraints.maxHeight - _collapsedHeight) /
                  (_expandedHeight - _collapsedHeight))
              .clamp(0.0, 1.0)
              .toDouble();
          return ClipRect(
            child: Stack(
              children: [
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 8,
                  // Hard swap instead of a per-frame large Opacity/saveLayer.
                  child: Visibility(
                    visible: t >= 0.6,
                    maintainState: true,
                    child: _searchField(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        Semantics(
          button: true,
          label: toggleTooltip,
          child: IconButton(
            tooltip: toggleTooltip,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: () => setState(() => _isGrid = !_isGrid),
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                key: ValueKey(_isGrid),
                _isGrid ? Icons.view_list_outlined : Icons.grid_view_rounded,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        SyncButton(onDone: _loadInitial, busy: _syncing),
        const SizedBox(width: 4),
        Semantics(
          button: true,
          label: 'Logout',
          child: IconButton(
            tooltip: 'Logout',
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
        ),
      ],
    );
  }

  Widget _searchField() {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      borderSide: BorderSide.none,
    );
    return TextField(
      controller: _searchController,
      textInputAction: TextInputAction.search,
      onChanged: _onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search colour, size or note',
        prefixIcon: const Icon(Icons.search),
        filled: true,
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _searchController,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.close),
                ),
        ),
      ),
    );
  }

  Widget _filters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          _chipRow('Colour', _colorOptions, _colorFilter,
              showDots: true,
              onChanged: (v) => setState(() {
                    _colorFilter = v;
                    _applyFilters();
                  })),
          const SizedBox(height: 8),
          _chipRow('Size', _sizeOptions, _sizeFilter,
              onChanged: (v) => setState(() {
                    _sizeFilter = v;
                    _applyFilters();
                  })),
        ],
      ),
    );
  }

  Widget _chipRow(
    String label,
    List<String> values,
    String selected, {
    bool showDots = false,
    required ValueChanged<String> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    // Clear is only useful once a filter is active.
    final showClear = _filtersActive;
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: values.length + (showClear ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (showClear && index == values.length) {
                  return _filterChip(
                    context: context,
                    scheme: scheme,
                    label: 'Clear',
                    selected: false,
                    avatar: const Icon(Icons.close, size: 16),
                    onSelected: (_) => _clearFilters(),
                  );
                }
                final value = values[index];
                final isSelected = selected == value;
                return _filterChip(
                  context: context,
                  scheme: scheme,
                  label: value,
                  selected: isSelected,
                  avatar: showDots && value != 'All'
                      ? ColorDot(color: value, size: 10)
                      : null,
                  onSelected: (_) => onChanged(value),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip({
    required BuildContext context,
    required ColorScheme scheme,
    required String label,
    required bool selected,
    required ValueChanged<bool> onSelected,
    Widget? avatar,
  }) {
    return FilterChip(
      avatar: avatar,
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
        ),
      ),
      selected: selected,
      showCheckmark: true,
      checkmarkColor: scheme.onPrimaryContainer,
      side: BorderSide(
        color: selected ? scheme.primary : scheme.outlineVariant,
        width: 1,
      ),
      backgroundColor: scheme.surfaceContainerHighest,
      selectedColor: scheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: onSelected,
    );
  }

  Widget _slidableCard(Bangle b) {
    return Slidable(
      groupTag: 'bangle-stock',
      startActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.25,
        children: [
          SlidableAction(
            onPressed: b.quantity > 0 ? (_) => _sell(b) : null,
            backgroundColor: AppColors.inStock,
            foregroundColor: Colors.white,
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
            backgroundColor: AppColors.outOfStock,
            foregroundColor: Colors.white,
            icon: Icons.delete_outline,
            label: 'Delete',
          ),
        ],
      ),
      child: BangleCard(
        bangle: b,
        onTap: () => _openForm(b),
        onSell: () => _sell(b),
        onPhotoTap: () => _openPhoto(b),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.itemCount,
    required this.totalQuantity,
    required this.lowCount,
  });

  final int itemCount;
  final int totalQuantity;
  final int lowCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: _stat(context, 'Items', '$itemCount',
                Icons.inventory_2_outlined, scheme.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _stat(context, 'Quantity', '$totalQuantity',
                Icons.layers_outlined, scheme.secondary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _stat(context, 'Low stock', '$lowCount',
                Icons.warning_amber_outlined, AppColors.lowStock),
          ),
        ],
      ),
    );
  }

  Widget _stat(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return SizedBox(
      height: 68,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 104,
              child: Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          value,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          label,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
