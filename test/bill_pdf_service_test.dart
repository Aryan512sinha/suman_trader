import 'dart:io';

import 'package:bangle_stock/models/shop_profile.dart';
import 'package:bangle_stock/services/bill_pdf_service.dart';
import 'package:bangle_stock/services/bill_share_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('money formatter uses Indian digit grouping and two decimals', () {
    expect(formatIndianMoney(123456.5), '₹1,23,456.50');
    expect(
      formatIndianMoney(4500, useRupeeSymbol: false),
      'Rs. 4,500.00',
    );
  });

  test('WhatsApp phone normalizer strips prefixes and punctuation', () {
    expect(normalizeWhatsAppPhone('+91 09876-543210'), '9109876543210');
    expect(normalizeWhatsAppPhone('09876 543210'), '919876543210');
    expect(normalizeWhatsAppPhone('98765-43210'), '919876543210');
  });

  test('PDF builder returns non-empty bytes with a local item photo', () async {
    final logoData = await rootBundle.load('assets/branding/logo.png');
    final photo = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'bill_pdf_test_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await photo.writeAsBytes(logoData.buffer.asUint8List());
    try {
      final bytes = await BillPdfService().buildBillPdf(
        bill: {
          'id': 12,
          'customer_type': 'wholesaler',
          'customer_name': 'Test customer',
          'firm_name': 'Test firm',
          'gst_no': 'GST123',
          'phone': '9876543210',
          'address': 'Test address',
          'total': 4500.0,
          'subtotal': 5000.0,
          'discount_percent': 10.0,
          'discount_amount': 500.0,
          'paid_amount': 3500.0,
          'due_amount': 1000.0,
          'created_at': 1794000000000,
        },
        items: [
          {
            'type': 'Churi',
            'description': 'Glass bangle',
            'color': 'Red',
            'size': '2.4',
            'sets': 2,
            'boxes': 1,
            'quantity': 3,
            'unit': 'set',
            'unit_price': 1500.0,
            'line_total': 4500.0,
            'image_path': photo.path,
          },
        ],
        shopProfile: const ShopProfile(
          shopName: 'SUMAN TRADERS',
          address: 'Shop address',
          email: 'sumantrader12@gmail.com',
        ),
      );

      expect(bytes, isNotEmpty);
    } finally {
      await photo.delete();
    }
  });
}
