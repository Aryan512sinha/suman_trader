import '../constants.dart';
import '../models/bangle.dart';

typedef StockPhotoMatch = ({Bangle bangle, double score});

/// Search covers stock descriptions, numeric codes, colour, size and unit.
List<Bangle> filterBangles(
  List<Bangle> items, {
  String search = '',
  String color = 'All',
  String size = 'All',
  String type = kAllTypes,
  List<StockPhotoMatch>? rankedMatches,
}) {
  final term = search.trim().toLowerCase();
  final visible = items.where((b) {
    final matchesType = type == kAllTypes || b.type == type;
    final matchesColor = color == 'All' || b.color == color;
    final matchesSize = size == 'All' || b.size == size;
    final matchesSearch = term.isEmpty ||
        b.description.toLowerCase().contains(term) ||
        b.color.toLowerCase().contains(term) ||
        b.size.toLowerCase().contains(term) ||
        b.unit.toLowerCase().contains(term) ||
        b.type.toLowerCase().contains(term) ||
        (b.id?.toString().contains(term) ?? false);
    return matchesType && matchesColor && matchesSize && matchesSearch;
  }).toList();
  if (rankedMatches != null) {
    final current = {for (final item in visible) item.id: item};
    return [
      for (final match in rankedMatches)
        if (current[match.bangle.id] case final item?)
          item.copyWith(imagePath: match.bangle.imagePath),
    ];
  }
  return visible;
}
