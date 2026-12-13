class BoxVariant {
  const BoxVariant({
    required this.color,
    required this.size,
    required this.setsPerBox,
    this.remainingSets,
  });

  final String color;
  final String size;
  final int setsPerBox;
  final int? remainingSets;

  Map<String, Object?> toJson() => {
        'color': color,
        'size': size,
        'sets_per_box': setsPerBox,
      };

  factory BoxVariant.fromJson(Map<String, dynamic> json) => BoxVariant(
        color: json['color'] as String,
        size: json['size'] as String,
        setsPerBox: (json['sets_per_box'] as num).toInt(),
        remainingSets: (json['remaining_sets'] as num?)?.toInt(),
      );
}

class OpenStockBox {
  const OpenStockBox({
    required this.id,
    required this.contents,
  });

  final String id;
  final List<BoxVariant> contents;
}

class BoxInventory {
  const BoxInventory({
    required this.id,
    required this.bangleId,
    required this.sealedBoxes,
    required this.configured,
    required this.variants,
    required this.openBoxes,
  });

  final String id;
  final int bangleId;
  final int sealedBoxes;
  final bool configured;
  final List<BoxVariant> variants;
  final List<OpenStockBox> openBoxes;

  int get totalOpenBoxes => openBoxes.length;

  int availableFor(BoxVariant variant, {int reservedBoxes = 0}) {
    final unreserved = sealedBoxes - reservedBoxes;
    return remainingFor(variant) +
        (unreserved > 0 ? unreserved * variant.setsPerBox : 0);
  }

  int remainingFor(BoxVariant variant) => openBoxes.fold<int>(
        0,
        (sum, box) =>
            sum +
            box.contents
                .where((entry) =>
                    entry.color == variant.color && entry.size == variant.size)
                .fold<int>(
                  0,
                  (subtotal, entry) =>
                      subtotal + (entry.remainingSets ?? entry.setsPerBox),
                ),
      );
}
