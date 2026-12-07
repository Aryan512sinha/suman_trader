import 'dart:io';

import 'package:flutter/services.dart';
import '../../widgets/sync_button.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../constants.dart';
import '../../db/db_helper.dart';
import '../../models/bangle.dart';
import '../../services/bangle_embedding_service.dart';
import '../../state/auth_session.dart';
import '../../sync/sync_service.dart';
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
  List<Bangle> _rankedMatches = [];
  Map<int, double> _similarityScores = {};
  String _selectedType = kBangleTypes.first;
  String? _photoPath;
  String? _loadError;
  String? _syncWarning;
  String? _searchError;
  List<double>? _queryEmbedding;
  int _unavailableImages = 0;
  bool _searching = false;
  bool _loading = true;

  List<Bangle> get _matchingItems => _queryEmbedding == null
      ? _items.where((bangle) => bangle.type == _selectedType).toList()
      : _rankedMatches;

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
      var items = await DbHelper.instance.getAll();
      if (mounted) setState(() => _items = items);
      if (Supabase.instance.isInitialized &&
          Supabase.instance.client.auth.currentUser != null) {
        try {
          await SyncService.instance.sync();
          items = await DbHelper.instance.getAll();
          if (mounted) {
            setState(() {
              _items = items;
              _syncWarning = null;
            });
          }
        } catch (error) {
          if (mounted) {
            setState(() => _syncWarning = 'Cloud sync failed: $error');
          }
        }
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _takePhoto() async {
    if (_searching) return;
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (photo != null && mounted) {
        setState(() {
          _photoPath = photo.path;
          _searchError = null;
          _queryEmbedding = null;
          _rankedMatches = [];
          _similarityScores = {};
          _searching = true;
        });
        final embedding =
            await BangleEmbeddingService.instance.embedFile(photo.path);
        if (!mounted) return;
        _queryEmbedding = embedding;
        await _rankMatches(embedding, _selectedType);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _searching = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open camera: ${error.message}')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchError = 'Could not match this photo: $error';
      });
    }
  }

  Future<void> _rankMatches(List<double> query, String type) async {
    if (mounted) {
      setState(() {
        _searching = true;
        _searchError = null;
        _unavailableImages = 0;
      });
    }
    try {
      final candidates =
          (await DbHelper.instance.getAll()).where((b) => b.type == type);
      final ranked = <({Bangle bangle, double score})>[];
      var unavailable = 0;
      var generatedEmbeddings = false;
      for (var bangle in candidates) {
        var embedding = bangle.imageEmbedding;
        if (embedding == null) {
          final withPhoto = await _ensureLocalPhoto(bangle);
          if (withPhoto == null) {
            unavailable++;
            continue;
          }
          bangle = withPhoto;
          embedding =
              await BangleEmbeddingService.instance.embedFile(bangle.imagePath);
          await DbHelper.instance.updateImageEmbedding(
            bangle.id!,
            embedding,
          );
          generatedEmbeddings = true;
          bangle = bangle.copyWith(imageEmbedding: embedding);
        }
        ranked.add((
          bangle: bangle,
          score: cosineSimilarity(query, embedding),
        ));
      }
      ranked.sort((left, right) => right.score.compareTo(left.score));
      final results = ranked.take(8).toList();
      final visible = <Bangle>[];
      for (final result in results) {
        var bangle = result.bangle;
        final withPhoto = await _ensureLocalPhoto(bangle);
        if (withPhoto == null) {
          unavailable++;
        } else {
          bangle = withPhoto;
        }
        visible.add(bangle);
      }
      if (generatedEmbeddings &&
          Supabase.instance.isInitialized &&
          Supabase.instance.client.auth.currentUser != null) {
        try {
          await SyncService.instance.push();
        } catch (error) {
          if (mounted) {
            setState(() => _syncWarning = 'Cloud sync failed: $error');
          }
        }
      }
      if (!mounted) return;
      final visibleById = {
        for (final item in visible)
          if (item.id != null) item.id!: item,
      };
      setState(() {
        _rankedMatches = visible;
        _similarityScores = {
          for (final result in results) result.bangle.id!: result.score,
        };
        _unavailableImages = unavailable;
        _items = [
          for (final item in _items) visibleById[item.id] ?? item,
        ];
      });
    } catch (error) {
      if (mounted) {
        setState(
            () => _searchError = 'Could not match inventory photos: $error');
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<Bangle?> _ensureLocalPhoto(Bangle bangle) async {
    if (bangle.imagePath.isNotEmpty && await File(bangle.imagePath).exists()) {
      return bangle;
    }
    final remotePath = bangle.imageRemotePath;
    if (remotePath == null || remotePath.isEmpty) return null;
    final localPath = await SyncService.instance.downloadPhoto(remotePath);
    if (localPath == null) return null;
    await DbHelper.instance.cacheDownloadedImage(
      id: bangle.id!,
      localPath: localPath,
      remotePath: remotePath,
    );
    return bangle.copyWith(imagePath: localPath);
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
          SyncButton(onDone: () async {}),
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
                if (type == null) return;
                setState(() => _selectedType = type);
                final query = _queryEmbedding;
                if (query != null) _rankMatches(query, type);
              },
            ),
            const SizedBox(height: 5),
            Text(
              kBangleTypes.join(' · '),
              style: textTheme.bodySmall?.copyWith(fontSize: 10),
            ),
            const SizedBox(height: 12),
            _photoSearchCard(textTheme),
            if (_searching) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(
                'Analyzing photo and ranking similar bangles...',
                style: textTheme.bodySmall,
              ),
            ],
            if (_searchError != null) ...[
              const SizedBox(height: 8),
              _statusMessage(_searchError!, textTheme, isError: true),
            ],
            if (_syncWarning != null) ...[
              const SizedBox(height: 8),
              _statusMessage(_syncWarning!, textTheme, isError: true),
            ],
            if (_unavailableImages > 0) ...[
              const SizedBox(height: 8),
              _statusMessage(
                '$_unavailableImages stock photo(s) were unavailable to compare.',
                textTheme,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              _queryEmbedding == null ? 'Matching result' : 'Closest matches',
              style: textTheme.bodySmall,
            ),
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
                  child: _inventoryCard(
                    item,
                    textTheme,
                    score: _similarityScores[item.id],
                  ),
                ),
          ],
        ),
      ),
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
                      onPressed: _searching ? null : _takePhoto,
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

  Widget _inventoryCard(
    Bangle bangle,
    TextTheme textTheme, {
    double? score,
  }) {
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
                  remotePath: bangle.imageRemotePath,
                  bangleId: bangle.id,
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
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (score != null)
                    Text(
                      score.toStringAsFixed(2),
                      style: textTheme.labelLarge?.copyWith(
                        color: AppColors.inStock,
                        fontSize: 11,
                      ),
                    ),
                  Text(
                    score == null ? 'Tap to sell' : 'Match score',
                    style: textTheme.bodySmall?.copyWith(fontSize: 9),
                  ),
                ],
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

  Widget _statusMessage(
    String message,
    TextTheme textTheme, {
    bool isError = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isError
            ? AppColors.outOfStock.withValues(alpha: 0.08)
            : AppColors.gold.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: textTheme.bodySmall?.copyWith(
          color: isError ? AppColors.outOfStock : AppColors.muted,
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
