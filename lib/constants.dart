import 'package:material_ui/material_ui.dart';

// Edit these lists any time to add/remove options.
const List<String> kColors = [
  'Red',
  'Yellow',
  'Green',
  'Blue',
  'Pink',
  'Orange',
  'Purple',
  'Maroon',
  'Black',
  'White',
  'Gold',
  'Silver',
  'Brown',
  'Peach',
  'Multicolour',
  'Other',
];

const List<String> kSizes = ["2'4", "2'6", "2'8", "2'12"];

const List<String> kUnits = ['Packet', 'Set'];

const kAllTypes = 'All';

const List<String> kBangleTypes = [
  'Churi',
  'Lathi',
  'Pola',
  'Metal',
  'Brass Metal',
  'Handkerchief',
  'Sankha',
  'Ship Chura',
  'Others',
];

/// Items at or below this count are shown as low stock.
const int kLowStockThreshold = 5;

/// Named swatches for the presets. Custom names get a stable hashed colour.
const Map<String, Color> kColorSwatches = {
  'Red': Color(0xFFD32F2F),
  'Yellow': Color(0xFFF4C430),
  'Green': Color(0xFF2E7D32),
  'Blue': Color(0xFF1976D2),
  'Pink': Color(0xFFEC407A),
  'Orange': Color(0xFFEF6C00),
  'Purple': Color(0xFF7B1FA2),
  'Maroon': Color(0xFF8E2A3C),
  'Black': Color(0xFF212121),
  'White': Color(0xFFFFFFFF),
  'Gold': Color(0xFFC9A24B),
  'Silver': Color(0xFF90A4AE),
  'Brown': Color(0xFF6D4C41),
  'Peach': Color(0xFFFFAB91),
  'Multicolour': Color(0xFF8E24AA),
  'Other': Color(0xFF9E9E9E),
};

Color swatchFor(String color) => kColorSwatches[color] ?? _hashSwatch(color);

/// Deterministic across runs (unlike String.hashCode).
Color _hashSwatch(String value) {
  final hash = value.codeUnits.fold<int>(0, (h, c) => h * 31 + c) & 0x7fffffff;
  return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.45, 0.45).toColor();
}
