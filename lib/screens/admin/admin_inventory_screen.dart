import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../state/auth_session.dart';
import '../../theme/app_colors.dart';
import '../../widgets/bangle_image.dart';
import '../../widgets/sell_sheet.dart';
import '../auth/login_screen.dart';
import 'admin_settings_screen.dart';

class AdminInventoryScreen extends StatefulWidget {
  const AdminInventoryScreen({super.key});

  @override
  State<AdminInventoryScreen> createState() => _AdminInventoryScreenState();
}

class _AdminInventoryScreenState extends State<AdminInventoryScreen> {
  final _picker = ImagePicker();
  List<Bangle> _items = [];
  String _selectedType = kBangleTypes.first;
  String? _photoPath;
  String? _loadError;
  bool _loading = true;

  List<Bangle> get _matchingItems =>
      _items.where((bangle) => bangle.type == _selectedType).toList();

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  Future<void> _loadInventory() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final items = await DbHelper.instance.getAll();
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (photo != null && mounted) {
        setState(() => _photoPath = photo.path);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open camera: ${error.message}')),
      );
    }
  }

  Future<void> _sell(Bangle bangle) async {
    final input = await showSellSheet(context, bangle);
    if (input == null || !mounted) return;

    final sold = await commitSale(
      id: bangle.id!,
      available: bangle.quantity,
      input: input.toString(),
    );
    if (sold == null || !mounted) return;

    final remaining = bangle.quantity - sold;
    _updateQuantity(bangle.id!, remaining);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('Sold $sold ${bangle.unit} · $remaining left'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await DbHelper.instance.restoreQuantity(
                bangle.id!,
                bangle.quantity,
              );
              if (mounted) _updateQuantity(bangle.id!, bangle.quantity);
            },
          ),
        ),
      );
  }

  void _updateQuantity(int id, int quantity) {
    setState(() {
      _items = [
        for (final item in _items)
          if (item.id == id) item.copyWith(quantity: quantity) else item,
      ];
    });
  }

  void _logout() {
    AuthSession.instance.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _showComingSoon(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label is coming soon')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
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
        onRefresh: _loadInventory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          children: [
            Text('Bangle type', style: textTheme.bodySmall),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _selectedType,
              isExpanded: true,
              decoration: const InputDecoration(
                filled: true,
                fillColor: AppColors.surfaceWhite,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              ),
              items: [
                for (final type in kBangleTypes)
                  DropdownMenuItem(value: type, child: Text(type)),
              ],
              onChanged: (type) {
                if (type != null) setState(() => _selectedType = type);
              },
            ),
            const SizedBox(height: 5),
            Text(
              kBangleTypes.join(' · '),
              style: textTheme.bodySmall?.copyWith(fontSize: 10),
            ),
            const SizedBox(height: 12),
            _photoSearchCard(textTheme),
            if (_photoPath != null) ...[
              const SizedBox(height: 6),
              Text(
                'Photo selected. Connect your AI matcher here to rank the results.',
                style: textTheme.bodySmall?.copyWith(color: AppColors.muted),
              ),
            ],
            const SizedBox(height: 12),
            Text('Matching result', style: textTheme.bodySmall),
            const SizedBox(height: 8),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_loadError != null)
              _loadErrorState(textTheme)
            else if (_matchingItems.isEmpty)
              _emptyState(textTheme)
            else
              for (final item in _matchingItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _inventoryCard(item, textTheme),
                ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomNavigation(textTheme),
    );
  }

  Widget _photoSearchCard(TextTheme textTheme) {
    return CustomPaint(
      painter: const _DashedBorderPainter(color: AppColors.gold),
      child: Container(
        constraints: const BoxConstraints(minHeight: 108),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_photoPath != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(_photoPath!),
                  width: 58,
                  height: 66,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 58,
                    height: 66,
                    child: Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Find stock by photo',
                    textAlign: TextAlign.center,
                    style: textTheme.titleMedium?.copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Click a photo of the bangle to check its stock',
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(fontSize: 10),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: 150,
                    height: 40,
                    child: FilledButton.icon(
                      onPressed: _takePhoto,
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: Text(
                          _photoPath == null ? 'Open camera' : 'Retake photo'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inventoryCard(Bangle bangle, TextTheme textTheme) {
    return Card(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.beigeBorder, width: 0.6),
      ),
      child: InkWell(
        onTap: bangle.quantity > 0 ? () => _sell(bangle) : null,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: BangleImage(
                  path: bangle.imagePath,
                  thumbnail: true,
                  width: 64,
                  height: 72,
                  semanticLabel: '${bangle.color} bangle stock photo',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${bangle.type} · ${bangle.color} · ${bangle.size}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(fontSize: 13),
                    ),
                    if (bangle.description.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        bangle.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(fontSize: 10),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      '${bangle.quantity} ${bangle.unit}${bangle.quantity == 1 ? '' : 's'}',
                      style: textTheme.titleMedium?.copyWith(
                        color: AppColors.inStock,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Tap to sell',
                style: textTheme.bodySmall?.copyWith(fontSize: 9),
              ),
            ],
          ),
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

  Widget _bottomNavigation(TextTheme textTheme) {
    const destinations = ['Inventory', 'Bill', 'Wholesalers', 'Income'];
    return SafeArea(
      top: false,
      child: Container(
        height: 54,
        decoration: const BoxDecoration(
          color: AppColors.surfaceWhite,
          border: Border(top: BorderSide(color: AppColors.beigeBorder)),
        ),
        child: Row(
          children: [
            for (var index = 0; index < destinations.length; index++)
              Expanded(
                child: InkWell(
                  onTap: index == 0
                      ? null
                      : () => _showComingSoon(destinations[index]),
                  child: Column(
                    children: [
                      Container(
                        height: 2,
                        color: index == 0 ? AppColors.gold : Colors.transparent,
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            destinations[index],
                            style: textTheme.bodySmall?.copyWith(
                              color: index == 0
                                  ? AppColors.darkGreen
                                  : AppColors.muted,
                              fontSize: 10,
                              fontWeight: index == 0
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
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

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(14),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 6).clamp(0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 10;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}
