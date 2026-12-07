class Wholesaler {
  final int? id;
  final String name;
  final String? firmName;
  final String? gstNo;
  final String? phone;
  final String? address;
  final DateTime? willPayOn;
  final DateTime createdAt;

  Wholesaler({
    this.id,
    required this.name,
    this.firmName,
    this.gstNo,
    this.phone,
    this.address,
    this.willPayOn,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();
}