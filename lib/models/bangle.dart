import 'dart:convert';

class Bangle {
  final int? id;
  final String imagePath;
  final String? imageRemotePath;
  final List<double>? imageEmbedding;
  final String type;
  final String description;
  final String color;
  final String size;
  final String unit; // Packet or Set
  final int quantity;
  final DateTime createdAt;
  final String addedBy;

  Bangle({
    this.id,
    required this.imagePath,
    this.imageRemotePath,
    this.imageEmbedding,
    this.type = 'Others',
    required this.description,
    required this.color,
    required this.size,
    required this.unit,
    required this.quantity,
    DateTime? createdAt,
    this.addedBy = 'staff',
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'imagePath': imagePath,
        'image_remote_path': imageRemotePath,
        'image_embedding':
            imageEmbedding == null ? null : jsonEncode(imageEmbedding),
        'type': type,
        'description': description,
        'color': color,
        'size': size,
        'unit': unit,
        'quantity': quantity,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
        'added_by': addedBy,
      };

  Bangle copyWith({
    int? id,
    String? imagePath,
    String? imageRemotePath,
    bool clearImageRemotePath = false,
    List<double>? imageEmbedding,
    int? quantity,
    String? addedBy,
  }) =>
      Bangle(
        id: id ?? this.id,
        imagePath: imagePath ?? this.imagePath,
        imageRemotePath: clearImageRemotePath
            ? null
            : imageRemotePath ?? this.imageRemotePath,
        imageEmbedding: imageEmbedding ?? this.imageEmbedding,
        type: type,
        description: description,
        color: color,
        size: size,
        unit: unit,
        quantity: quantity ?? this.quantity,
        createdAt: createdAt,
        addedBy: addedBy ?? this.addedBy,
      );

  factory Bangle.fromMap(Map<String, dynamic> m) => Bangle(
        id: m['id'] as int?,
        imagePath: m['imagePath'] as String? ?? '',
        imageRemotePath: m['image_remote_path'] as String?,
        imageEmbedding: _readEmbedding(m['image_embedding']),
        type: m['type'] as String? ?? 'Others',
        description: m['description'] as String,
        color: m['color'] as String,
        size: m['size'] as String,
        unit: m['unit'] as String,
        quantity: m['quantity'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (m['created_at'] ?? m['createdAt']) as int),
        addedBy: m['added_by'] as String? ?? 'staff',
      );

  static List<double>? _readEmbedding(Object? value) {
    if (value == null) return null;
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! List) {
      throw const FormatException('Bangle embedding must be a JSON array');
    }
    return decoded.map((element) {
      if (element is! num || !element.isFinite) {
        throw const FormatException(
            'Bangle embedding contains an invalid value');
      }
      return element.toDouble();
    }).toList(growable: false);
  }
}
