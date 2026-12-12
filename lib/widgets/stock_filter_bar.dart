import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../design/st_tokens.dart';
import '../services/bangle_embedding_service.dart';
import '../services/photo_match_service.dart';
import '../utils/stock_filters.dart';

class StockFilterBar extends StatefulWidget {
  const StockFilterBar({
    super.key,
    required this.type,
    required this.onTypeChanged,
    required this.matching,
    required this.onMatchesChanged,
    this.stockSnapshot,
    this.search = '',
    this.color = 'All',
    this.size = 'All',
  });

  final Object? stockSnapshot;
  final String type;
  final ValueChanged<String> onTypeChanged;
  final bool matching;
  final ValueChanged<List<StockPhotoMatch>?> onMatchesChanged;
  final String search;
  final String color;
  final String size;

  @override
  State<StockFilterBar> createState() => _StockFilterBarState();
}

class _StockFilterBarState extends State<StockFilterBar>
    with AutomaticKeepAliveClientMixin {
  PhotoMatchSession? _session;

  @override
  bool get wantKeepAlive => true;

  bool _busy = false;
  String? _photoPath;
  List<double>? _queryEmbedding;
  int _request = 0;

  @override
  void didUpdateWidget(covariant StockFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stockSnapshot != widget.stockSnapshot) _session = null;
    if (oldWidget.matching && !widget.matching) {
      _request++;
      _session = null;
      _queryEmbedding = null;
      _photoPath = null;
      _busy = false;
    } else if (_queryEmbedding != null &&
        (oldWidget.stockSnapshot != widget.stockSnapshot ||
            oldWidget.type != widget.type ||
            oldWidget.search != widget.search ||
            oldWidget.color != widget.color ||
            oldWidget.size != widget.size)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _queryEmbedding != null) _rankMatches();
      });
    }
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    var request = _request;
    setState(() => _busy = true);
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (photo == null || !mounted || request != _request) return;
      request = ++_request;
      setState(() {
        _photoPath = photo.path;
        _session = null;
        _queryEmbedding = null;
      });
      widget.onMatchesChanged(const []);
      final embedding =
          await BangleEmbeddingService.instance.embedFile(photo.path);
      if (!mounted || request != _request) return;
      _queryEmbedding = embedding;
      await _rankMatches();
    } catch (error) {
      if (mounted && request == _request) {
        _message('Could not match this photo: $error');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  Future<void> _rankMatches() async {
    final request = ++_request;
    setState(() => _busy = true);
    try {
      final result = await rankStockMatches(_queryEmbedding!, widget.type,
          search: widget.search,
          color: widget.color,
          size: widget.size,
          session: _session ??= PhotoMatchSession());
      if (result.generatedEmbeddings) {
        unawaited(syncGeneratedEmbeddings((message) {
          if (mounted) _message(message);
        }));
      }
      if (!mounted || request != _request) return;
      widget.onMatchesChanged(result.matches);
      final warning = [
        if (result.unavailable > 0)
          '${result.unavailable} stock photo(s) could not be compared.',
      ].join(' ');
      if (warning.isNotEmpty) _message(warning);
    } catch (error) {
      if (mounted && request == _request) {
        _message('Could not match inventory photos: $error');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  void _message(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: STTokens.searchFieldHeight,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Bangle type',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: STTokens.space12),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: widget.type,
                      isExpanded: true,
                      isDense: true,
                      onChanged: (value) {
                        if (value != null) widget.onTypeChanged(value);
                      },
                      items: [
                        for (final type in [kAllTypes, ...kBangleTypes])
                          DropdownMenuItem(value: type, child: Text(type)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: STTokens.space8),
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : _pickPhoto,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, STTokens.searchFieldHeight),
                  padding:
                      const EdgeInsets.symmetric(horizontal: STTokens.space8),
                ),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.camera_alt_outlined, size: 18),
                      SizedBox(width: STTokens.space8),
                      Text('Find by photo'),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_photoPath case final path?)
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(STTokens.radiusSm),
                child: Image.file(File(path),
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    semanticLabel: 'Query photo',
                    errorBuilder: (_, __, ___) => const SizedBox.square(
                        dimension: 44,
                        child: Icon(Icons.broken_image_outlined))),
              ),
              const SizedBox(width: STTokens.space8),
              Flexible(
                child: InputChip(
                  label: const Text('Closest matches',
                      overflow: TextOverflow.ellipsis),
                  deleteButtonTooltipMessage: 'Clear photo match',
                  onDeleted: () => widget.onMatchesChanged(null),
                ),
              ),
              TextButton(
                  onPressed: _busy ? null : _pickPhoto,
                  child: const Text('Retake')),
            ],
          ),
      ],
    );
  }
}
