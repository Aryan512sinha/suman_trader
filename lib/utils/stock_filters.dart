import '../models/bangle.dart';

/// Search covers the fields a shopkeeper actually types: note, colour, size and unit.
List<Bangle> filterBangles(
  List<Bangle> items, {
  required String search,
  required String color,
  required String size,
}) {
  final term = search.trim().toLowerCase();
  return items.where((b) {
    final matchesColor = color == 'All' || b.color == color;
    final matchesSize = size == 'All' || b.size == size;
    final matchesSearch = term.isEmpty ||
        b.description.toLowerCase().contains(term) ||
        b.color.toLowerCase().contains(term) ||
        b.size.toLowerCase().contains(term) ||
        b.unit.toLowerCase().contains(term);
    return matchesColor && matchesSize && matchesSearch;
  }).toList();
}
