import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../design/st_widgets.dart';
import '../models/bangle.dart';
import '../services/photo_match_service.dart';
import 'bangle_image.dart';
import 'photo_viewer.dart';

class BangleCard extends StatelessWidget {
  const BangleCard({
    super.key,
    required this.bangle,
    this.onTap,
    this.onSell,
    this.showSell = true,
    this.detail,
    this.matchScore,
    this.heroTag,
  });

  final Bangle bangle;
  final VoidCallback? onTap;
  final VoidCallback? onSell;
  final bool showSell;
  final String? detail;
  final double? matchScore;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final tag = heroTag ?? context;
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
      subtitle: '${bangle.type} · ${bangle.size}',
      matchLabel:
          matchScore == null ? null : 'Match ${matchScore!.toStringAsFixed(2)}',
      sets: bangle.sets,
      boxes: bangle.boxes,
      dotColor: swatchFor(bangle.color),
      onTap: onTap,
      onSell: onSell,
      showSell: showSell,
      detail: detail,
    );
  }
}
