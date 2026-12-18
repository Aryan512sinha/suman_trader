import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../design/st_tokens.dart';
import '../design/st_widgets.dart';
import '../models/bangle.dart';
import '../models/box_inventory.dart';
import '../services/photo_match_service.dart';
import 'bangle_image.dart';
import 'photo_viewer.dart';

class BangleCard extends StatefulWidget {
  const BangleCard({
    super.key,
    required this.bangle,
    this.boxInventory,
    this.onTap,
    this.onSell,
    this.showSell = true,
    this.detail,
    this.matchScore,
    this.heroTag,
  });

  final Bangle bangle;
  final BoxInventory? boxInventory;
  final VoidCallback? onTap;
  final VoidCallback? onSell;
  final bool showSell;
  final String? detail;
  final double? matchScore;
  final Object? heroTag;

  @override
  State<BangleCard> createState() => _BangleCardState();
}

class _BangleCardState extends State<BangleCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final bangle = widget.bangle;
    final inventory =
        widget.boxInventory?.configured == true ? widget.boxInventory : null;
    final wholeBoxes = inventory?.isWholeOnly == true;
    final bundle = inventory?.isBundle == true && !wholeBoxes;
    final tag = widget.heroTag ?? context;
    Future<void> zoom() async {
      String? path;
      try {
        path = await resolveStockPhoto(bangle);
      } catch (_) {
        // The viewer shows its unavailable state if the photo cannot be fetched.
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PhotoViewer(
          path: path ?? bangle.imagePath,
          heroTag: tag,
          semanticLabel: 'Zoomed ${bangle.color} bangle photo',
        ),
      ));
    }

    final boxDetails = inventory == null
        ? null
        : wholeBoxes
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Whole boxes by colour and size'),
                  for (final variant in inventory.variants)
                    Text('${variant.color} · ${variant.size}: '
                        '${inventory.availableFor(variant)} boxes'),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${inventory.isBundle ? 'Sealed bundles' : 'Sealed boxes'}: '
                    '${inventory.sealedBoxes} · '
                    '${inventory.isBundle ? 'Open bundles' : 'Open boxes'}: '
                    '${inventory.totalOpenBoxes}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (inventory.variants.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(inventory.isBundle
                        ? 'Boxes in each sealed bundle'
                        : 'Contents of each sealed box'),
                    for (final variant in inventory.variants)
                      Text(
                        inventory.isBundle
                            ? '${variant.boxesPerBundle} × ${variant.color} ${variant.size} boxes'
                            : '${variant.setsPerBox} × ${variant.color} ${variant.size}',
                        style: const TextStyle(color: STTokens.inkSoft),
                      ),
                  ],
                  for (var i = 0; i < inventory.openBoxes.length; i++) ...[
                    const SizedBox(height: 6),
                    Text(
                        '${inventory.isBundle ? 'Open bundle' : 'Open box'} ${i + 1}'),
                    for (final variant in inventory.openBoxes[i].contents)
                      Text(
                        '${variant.remainingSets ?? 0} × ${variant.color} ${variant.size} '
                        '${inventory.isBundle ? 'boxes left' : 'left'}',
                        style: const TextStyle(color: STTokens.inkSoft),
                      ),
                  ],
                ],
              );
    void toggleDetails() => setState(() => _expanded = !_expanded);
    final bundleSizes =
        inventory?.variants.map((variant) => variant.size).toSet();

    return STStockCard(
      photo: BangleImage(
        path: bangle.imagePath,
        remotePath: bangle.imageRemotePath,
        bangleId: bangle.id,
        heroTag: tag,
        thumbnail: true,
        semanticLabel: '${bangle.color} bangle photo',
        onTap: zoom,
        onLongPress: zoom,
      ),
      title: bangle.color,
      description: bangle.description.trim().isEmpty
          ? bangle.type
          : bangle.description.trim(),
      subtitle: bundle
          ? '${bundleSizes!.length == 1 ? bundleSizes.single : 'Mixed sizes'} · ${bangle.type} · Bundle of 20'
          : wholeBoxes
              ? '${bundleSizes!.length == 1 ? bundleSizes.single : 'Mixed sizes'} · ${bangle.type} · Whole boxes'
              : '${bangle.size} · ${bangle.type}',
      matchLabel: widget.matchScore == null
          ? null
          : 'Match ${widget.matchScore!.toStringAsFixed(2)}',
      sets: bangle.sets,
      boxes: bangle.boxes,
      setsLabel: wholeBoxes
          ? 'loose box'
          : bundle
              ? 'inner box'
              : 'set',
      setsPluralLabel: wholeBoxes
          ? 'loose boxes'
          : bundle
              ? 'inner boxes'
              : 'sets',
      boxesLabel: bundle
          ? 'sealed bundle'
          : wholeBoxes
              ? 'sealed box'
              : 'box',
      boxesPluralLabel: bundle
          ? 'sealed bundles'
          : wholeBoxes
              ? 'sealed boxes'
              : 'boxes',
      dotColor: swatchFor(bangle.color),
      onTap: widget.onTap ?? (inventory == null ? null : toggleDetails),
      onSell: widget.onSell,
      showSell: widget.showSell,
      detail: widget.detail,
      trailingAction: inventory != null && widget.onTap != null
          ? IconButton(
              tooltip: _expanded ? 'Hide box details' : 'Show box details',
              onPressed: toggleDetails,
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            )
          : null,
      expandedContent: _expanded ? boxDetails : null,
    );
  }
}
