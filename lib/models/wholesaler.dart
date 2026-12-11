class Wholesaler {
  final int? id;
  final String name;
  final String? firmName;
  final String? gstNo;
  final String? phone;
  final String? address;
  final double openingDue;
  final DateTime? willPayOn;
  final DateTime createdAt;

  Wholesaler({
    this.id,
    required this.name,
    this.firmName,
    this.gstNo,
    this.phone,
    this.address,
    this.openingDue = 0,
    this.willPayOn,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'firm_name': firmName,
        'gst_no': gstNo,
        'phone': phone,
        'address': address,
        'opening_due': openingDue,
        'expected_pay_date': willPayOn?.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Wholesaler.fromMap(Map<String, Object?> row) => Wholesaler(
        id: row['id'] as int?,
        name: row['name'] as String,
        firmName: row['firm_name'] as String?,
        gstNo: row['gst_no'] as String?,
        phone: row['phone'] as String?,
        address: row['address'] as String?,
        openingDue: (row['opening_due'] as num?)?.toDouble() ?? 0,
        willPayOn: switch (row['expected_pay_date']) {
          final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
          _ => null,
        },
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
      );
}
