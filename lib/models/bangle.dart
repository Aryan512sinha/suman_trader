import 'dart:convert';

import '../constants.dart';

class Bangle {
  final int? id;
  final String imagePath;
  final String? imageRemotePath;
  final List<double>? imageEmbedding;
  final String type;
  final String description;
  final String color;
  final String size;
  final int sets;
  final int boxes;
  final String unit;
  int get quantity => sets + boxes;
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
    String? unit,
    int? quantity,
    int? sets,
    int? boxes,
    DateTime? createdAt,
    this.addedBy = 'staff',
  })  : sets = sets ?? ((unit?.toLowerCase() == 'set') ? quantity ?? 0 : 0),
        boxes = boxes ??
            ((unit?.toLowerCase() == 'packet' || unit?.toLowerCase() == 'box')
                ? quantity ?? 0
                : 0),
        unit = _unitLabel(
          sets ?? ((unit?.toLowerCase() == 'set') ? quantity ?? 0 : 0),
          boxes ??
              ((unit?.toLowerCase() == 'packet' || unit?.toLowerCase() == 'box')
                  ? quantity ?? 0
                  : 0),
          unit,
        ),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    if (type == kAllTypes) {
      throw ArgumentError.value(type, 'type', 'Choose a stock type.');
    }
    return {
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
      'sets': sets,
      'boxes': boxes,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'added_by': addedBy,
    };
  }

  Bangle copyWith({
    int? id,
    String? imagePath,
    String? imageRemotePath,
    bool clearImageRemotePath = false,
    List<double>? imageEmbedding,
    int? sets,
    int? boxes,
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
        sets: sets ?? this.sets,
        boxes: boxes ?? this.boxes,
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
        unit: m['unit'] as String?,
        quantity: (m['quantity'] as num?)?.toInt(),
        sets: (m['sets'] as num?)?.toInt(),
        boxes: (m['boxes'] as num?)?.toInt(),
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

  static String _unitLabel(int sets, int boxes, String? fallback) {
    if (sets > 0 && boxes > 0) return 'Set + Box';
    if (sets > 0) return 'Set';
    if (boxes > 0) return 'Box';
    if (fallback?.toLowerCase() == 'set') return 'Set';
    return 'Box';
  }
}
