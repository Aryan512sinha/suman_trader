/// Shared option rules for preset + custom colours/sizes.
const int kMaxColorLength = 20;
const int kMaxSizeLength = 10;

bool sameOption(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

String normalizeCustomColor(String raw) => _titleCase(raw.trim());

String normalizeCustomSize(String raw) => raw.trim();

String _titleCase(String value) => value
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1).toLowerCase())
    .join(' ');

/// Presets first, then saved/custom values, de-duplicated case-insensitively.
List<String> buildOptions(List<String> presets, Iterable<String> saved) {
  final options = <String>[];
  final seen = <String>{};
  for (final value in [...presets, ...saved]) {
    final text = value.trim();
    if (text.isEmpty) continue;
    final key = text.toLowerCase();
    if (seen.add(key)) options.add(text);
  }
  return options;
}

bool isCustomOption(String value, List<String> presets) =>
    !presets.any((preset) => sameOption(preset, value));
