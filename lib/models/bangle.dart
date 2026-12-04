class Bangle {
  final int? id;
  final String imagePath;
  final String type;
  final String description;
  final String color;
  final String size;
  final String unit; // Packet or Set
  final int quantity;
  final DateTime createdAt;

  Bangle({
    this.id,
    required this.imagePath,
    this.type = 'Others',
    required this.description,
    required this.color,
    required this.size,
    required this.unit,
    required this.quantity,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'imagePath': imagePath,
        'type': type,
        'description': description,
        'color': color,
        'size': size,
        'unit': unit,
        'quantity': quantity,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  Bangle copyWith({int? id, String? imagePath, int? quantity}) => Bangle(
        id: id ?? this.id,
        imagePath: imagePath ?? this.imagePath,
        type: type,
        description: description,
        color: color,
        size: size,
        unit: unit,
        quantity: quantity ?? this.quantity,
        createdAt: createdAt,
      );

  factory Bangle.fromMap(Map<String, dynamic> m) => Bangle(
        id: m['id'] as int?,
        imagePath: m['imagePath'] as String,
        type: m['type'] as String? ?? 'Others',
        description: m['description'] as String,
        color: m['color'] as String,
        size: m['size'] as String,
        unit: m['unit'] as String,
        quantity: m['quantity'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      );
}
