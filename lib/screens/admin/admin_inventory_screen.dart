import 'package:material_ui/material_ui.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../state/auth_session.dart';
import '../../sync/sync_reload_mixin.dart';
import '../../theme/app_colors.dart';
import '../../utils/stock_filters.dart';
import '../../widgets/bangle_card.dart';
import '../../widgets/stock_filter_bar.dart';
import '../../widgets/sync_button.dart';
import '../auth/login_screen.dart';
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
  String _selectedType = kAllTypes;
  String? _loadError;
  List<StockPhotoMatch>? _photoMatches;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  Future<void> _loadInventory() async {
    if (!mounted) return;
    try {
      final load = Stopwatch()..start();
      final items = await DbHelper.instance.getAll(includeEmbeddings: false);
      if (mounted) {
        if (_loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            debugPrint(
                '[perf] first admin inventory frame after load started: ${load.elapsedMilliseconds} ms');
          });
        }
        setState(() {
          _items = items;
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

  void _logout() {
    AuthSession.instance.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scores = {
      for (final match in _photoMatches ?? const <StockPhotoMatch>[])
        match.bangle.id: match.score,
    };
    final textTheme = Theme.of(context).textTheme;
    final matchingItems = filterBangles(_items,
        type: _selectedType, rankedMatches: _photoMatches);
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        toolbarHeight: 72,
        backgroundColor: AppColors.darkGreen,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Admin',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.gold,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Inventory',
              style: textTheme.titleLarge?.copyWith(color: Colors.white),
            ),
          ],
        ),
        actions: [
          SyncButton(onDone: _loadInventory, busy: syncing),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const AdminSettingsScreen(),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: _logout,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => refreshLocalThenSync(_loadInventory),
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
                    stockSnapshot: _items,
                    type: _selectedType,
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
                onSell: () => _startBill(item),
                matchScore: scores[item.id],
                detail: item.description.isEmpty ? null : item.description,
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
          'No ${_selectedType.toLowerCase()} stock has been added yet.',
          textAlign: TextAlign.center,
          style: textTheme.bodySmall,
        ),
      ),
    );
  }
}
