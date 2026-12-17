import 'package:material_ui/material_ui.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../models/box_inventory.dart';
import '../../design/st_widgets.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../sync/sync_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/stock_filters.dart';
import '../../widgets/bangle_card.dart';
import '../../widgets/stock_filter_bar.dart';
import '../../widgets/sync_button.dart';
import 'admin_settings_screen.dart';
import 'admin_bill_screen.dart';

class AdminInventoryScreen extends StatefulWidget {
  const AdminInventoryScreen({super.key});

  @override
  State<AdminInventoryScreen> createState() => _AdminInventoryScreenState();
}

class _AdminInventoryScreenState extends State<AdminInventoryScreen>
    with SyncAndReloadMixin<AdminInventoryScreen> {
  List<Bangle> _items = [];
  Map<int, BoxInventory> _boxInventories = {};
  Map<String, String> _staffNames = {};
  final TextEditingController _searchController = TextEditingController();
  String _selectedType = kAllTypes;
  String _search = '';
  String? _loadError;
  List<StockPhotoMatch>? _photoMatches;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadInventory();
    _refreshStaffNames();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshStaffNames() async {
    Future<void> readCache() async {
      final rows = await (await DbHelper.instance.db).query('profiles_cache');
      if (!mounted) return;
      setState(() {
        _staffNames = {
          for (final row in rows)
            row['id'] as String: row['username'] as String,
        };
      });
    }

    try {
      await readCache();
      if (!mounted) return;
      await SyncService.instance.fetchProfiles();
      await readCache();
    } catch (error) {
      debugPrint('[profiles] using cached names: $error');
    }
  }

  Future<void> _loadInventory() async {
    if (!mounted) return;
    try {
      final load = Stopwatch()..start();
      final items = await DbHelper.instance.getAll(includeEmbeddings: false);
      final boxInventories = await DbHelper.instance.getBoxInventories();
      if (mounted) {
        if (_loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            debugPrint(
                '[perf] first admin inventory frame after load started: ${load.elapsedMilliseconds} ms');
          });
        }
        setState(() {
          _items = items;
          _boxInventories = boxInventories;
          _loadError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startBill(Bangle bangle) async {
    await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => AdminBillScreen(
          initialBangle: bangle,
          closeOnSave: true,
        ),
      ),
    );
    if (mounted) await _loadInventory();
  }

  @override
  Widget build(BuildContext context) {
    final scores = {
      for (final match in _photoMatches ?? const <StockPhotoMatch>[])
        match.bangle.id: match.score,
    };
    final textTheme = Theme.of(context).textTheme;
    final matchingItems = filterBangles(_items,
        type: _selectedType, search: _search, rankedMatches: _photoMatches);
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: STHeader(
        eyebrow: 'Admin',
        title: 'Inventory',
        actions: [
          STHeaderAction.control(
            control: SyncButton(
              onDone: () =>
                  Future.wait([_loadInventory(), _refreshStaffNames()]),
              busy: syncing,
            ),
          ),
          STHeaderAction(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AdminSettingsScreen()),
            ),
            icon: Icons.settings_outlined,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          refreshLocalThenSync(_loadInventory),
          _refreshStaffNames(),
        ]),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          itemCount: 1 +
              (_loading || _loadError != null || matchingItems.isEmpty
                  ? 1
                  : matchingItems.length),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: StockFilterBar(
                    inventoryLayout: true,
                    staffSearch: STSearchField(
                      controller: _searchController,
                      hint: 'Search description, code, colour or size',
                      onChanged: (value) =>
                          setState(() => _search = value.trim()),
                    ),
                    stockSnapshot: _items,
                    type: _selectedType,
                    search: _search,
                    onTypeChanged: (type) =>
                        setState(() => _selectedType = type),
                    matching: _photoMatches != null,
                    onMatchesChanged: (matches) =>
                        setState(() => _photoMatches = matches),
                  ));
            }
            if (_loading) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: CircularProgressIndicator(),
                ),
              );
            }
            if (_loadError != null) {
              return _loadErrorState(textTheme);
            }
            if (matchingItems.isEmpty) {
              return _emptyState(textTheme);
            }
            final item = matchingItems[index - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BangleCard(
                bangle: item,
                boxInventory: _boxInventories[item.id],
                onSell: () => _startBill(item),
                matchScore: scores[item.id],
                detail: [
                  if (item.description.trim().isNotEmpty)
                    item.description.trim(),
                  [
                    if (item.id != null) 'Code #${item.id}',
                    'Added by ${_staffNames[item.addedBy] ?? 'Unknown staff'}',
                  ].join(' · '),
                ].where((value) => value.isNotEmpty).join('\n'),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _loadErrorState(TextTheme textTheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Icon(Icons.error_outline, color: AppColors.outOfStock),
            const SizedBox(height: 8),
            Text('Could not load inventory: $_loadError',
                style: textTheme.bodySmall),
            TextButton.icon(
              onPressed: _loadInventory,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(TextTheme textTheme) {
    return Card(
      color: AppColors.surfaceWhite,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          _search.isEmpty
              ? 'No ${_selectedType.toLowerCase()} stock has been added yet.'
              : 'No stock matched "$_search".',
          textAlign: TextAlign.center,
          style: textTheme.bodySmall,
        ),
      ),
    );
  }
}
