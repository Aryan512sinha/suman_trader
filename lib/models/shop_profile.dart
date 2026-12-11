class ShopProfile {
  const ShopProfile({
    required this.shopName,
    this.address,
    this.phone,
    this.gstNo,
    this.email,
    this.footerNote,
  });

  final String shopName;
  final String? address;
  final String? phone;
  final String? gstNo;
  final String? email;
  final String? footerNote;
}
