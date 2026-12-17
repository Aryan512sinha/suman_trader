import 'billing_calculations.dart';
import '../design/st_tokens.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/shop_profile.dart';

final _indianInteger = NumberFormat.decimalPattern('en_IN');

String formatIndianMoney(
  num value, {
  bool useRupeeSymbol = true,
}) {
  final parts = value.abs().toStringAsFixed(2).split('.');
  final integer = int.tryParse(parts.first);
  final grouped =
      integer == null ? parts.first : _indianInteger.format(integer);
  final sign = value < 0 ? '-' : '';
  final symbol = useRupeeSymbol ? '₹' : 'Rs. ';
  return '$symbol$sign$grouped.${parts.last}';
}

class BillPdfService {
  static const fallbackShopName = 'SUMAN TRADERS';
  static const fallbackEmail = 'sumantrader12@gmail.com';

  static pw.Widget _itemCell(
    Map<String, Object?> item,
    Uint8List? photoBytes,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (photoBytes != null)
            pw.Padding(
              padding: const pw.EdgeInsets.only(right: 5),
              child: pw.Image(
                pw.MemoryImage(photoBytes),
                width: 38,
                height: 38,
                fit: pw.BoxFit.cover,
              ),
            ),
          pw.Expanded(child: pw.Text(_itemDescription(item))),
        ],
      ),
    );
  }

  Future<Uint8List> buildBillPdf({
    required Map<String, Object?> bill,
    required List<Map<String, Object?>> items,
    ShopProfile? shopProfile,
  }) async {
    var supportsRupee = true;
    pw.Font regularFont;
    pw.Font boldFont;
    try {
      final regular =
          await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
      regularFont = pw.Font.ttf(regular);
      boldFont = pw.Font.ttf(bold);
    } catch (_) {
      supportsRupee = false;
      regularFont = pw.Font.helvetica();
      boldFont = pw.Font.helveticaBold();
    }

    String money(num value) {
      return formatIndianMoney(
        value,
        useRupeeSymbol: supportsRupee,
      );
    }

    final profile = shopProfile;
    final document = pw.Document();
    final customerName = _text(bill['customer_name']);
    final isWholesaler = bill['customer_type'] == 'wholesaler';
    final total = _number(bill['total']);
    final transportation = isWholesaler ? _number(bill['transportation_charge']) : 0.0;
    final packing = isWholesaler ? _number(bill['packing_charge']) : 0.0;
    Uint8List? logoBytes;
    try {
      logoBytes = (await rootBundle.load('assets/branding/logo.png'))
          .buffer
          .asUint8List();
    } catch (_) {
      logoBytes = null;
    }
    final itemPhotos = <Uint8List?>[];
    for (final item in items) {
      final path = _text(item['image_path']);
      if (path.isEmpty) {
        itemPhotos.add(null);
        continue;
      }
      try {
        itemPhotos.add(await File(path).readAsBytes());
      } catch (_) {
        itemPhotos.add(null);
      }
    }

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        footer: (_) {
          final note = _text(profile?.footerNote);
          if (note.isEmpty) return pw.SizedBox();
          return pw.Container(
            alignment: pw.Alignment.center,
            margin: const pw.EdgeInsets.only(top: 18),
            child: pw.Text(note, textAlign: pw.TextAlign.center),
          );
        },
        build: (context) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logoBytes != null)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(right: 12),
                  child: pw.Image(
                    pw.MemoryImage(logoBytes),
                    width: 82,
                    height: 58,
                    fit: pw.BoxFit.contain,
                  ),
                ),
              pw.Expanded(
                child: pw.Text(
                  profile?.shopName.trim().isNotEmpty == true
                      ? profile!.shopName
                      : fallbackShopName,
                  style: const pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          for (final line in [
            profile?.address,
            profile?.phone == null ? null : 'Phone: ${profile!.phone}',
            profile?.gstNo == null ? null : 'GST: ${profile!.gstNo}',
            'Email: ${_text(profile?.email).isEmpty ? fallbackEmail : profile!.email}',
          ])
            if (_text(line).isNotEmpty) pw.Text(_text(line)),
          pw.SizedBox(height: 14),
          pw.Divider(),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Bill #${bill['id']}',
                style: const pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text('Created: ${_formatDateTime(bill['created_at'])}'),
            ],
          ),
          if (bill['will_pay_on'] case final int expected when isWholesaler)
            pw.Text(
                'Expected date: ${DateFormat.yMMMd().format(kolkataDate(DateTime.fromMillisecondsSinceEpoch(expected)))}'),
          pw.SizedBox(height: 12),
          pw.Text(
            'Customer: $customerName',
            style: const pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          if (isWholesaler)
            for (final line in [
              bill['firm_name'] == null
                  ? null
                  : 'Firm: ${_text(bill['firm_name'])}',
              bill['gst_no'] == null ? null : 'GST: ${_text(bill['gst_no'])}',
              bill['phone'] == null ? null : 'Phone: ${_text(bill['phone'])}',
              bill['address'] == null
                  ? null
                  : 'Address: ${_text(bill['address'])}',
            ])
              if (_text(line).isNotEmpty) pw.Text(_text(line)),
          pw.SizedBox(height: 16),
          pw.Table(
            border: pw.TableBorder.all(
                color: PdfColor.fromInt(STTokens.line.toARGB32()), width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(4),
              1: pw.FlexColumnWidth(1.7),
              2: pw.FlexColumnWidth(1.5),
              3: pw.FlexColumnWidth(1.7),
            },
            children: [
              pw.TableRow(
                decoration: pw.BoxDecoration(
                    color: PdfColor.fromInt(STTokens.tint.toARGB32())),
                children: [
                  _tableCell('Item', bold: true),
                  _tableCell('Qty', bold: true),
                  _tableCell('Rate', bold: true, alignRight: true),
                  _tableCell('Amount', bold: true, alignRight: true),
                ],
              ),
              for (var index = 0; index < items.length; index++)
                pw.TableRow(
                  children: [
                    _itemCell(items[index], itemPhotos[index]),
                    _tableCell(_quantity(items[index])),
                    _tableCell(money(_number(items[index]['unit_price'])),
                        alignRight: true),
                    _tableCell(money(_number(items[index]['line_total'])),
                        alignRight: true),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 14),
          if (isWholesaler) ...[
            _totalRow('Subtotal', money(_number(bill['subtotal']))),
            _totalRow(
              'Discount (${_number(bill['discount_percent']).toStringAsFixed(2)}%)',
              '-${money(_number(bill['discount_amount']))}',
            ),
          ],
          if (isWholesaler) ...[
            _totalRow('Product total', money(total)),
            _totalRow('Transportation charge', money(transportation)),
            _totalRow('Packing charge', money(packing)),
          ],
          _totalRow('Total', money(total + transportation + packing), bold: true),
          if (isWholesaler) ...[
            _totalRow('Product paid', money(_number(bill['paid_amount']))),
            _totalRow('Product due', money(_number(bill['due_amount']))),
          ],
        ],
      ),
    );
    return document.save();
  }

  static pw.Widget _tableCell(
    String text, {
    bool bold = false,
    bool alignRight = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        text,
        textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
        style: bold ? const pw.TextStyle(fontWeight: pw.FontWeight.bold) : null,
      ),
    );
  }

  static pw.Widget _totalRow(String label, String amount, {bool bold = false}) {
    final style =
        bold ? const pw.TextStyle(fontWeight: pw.FontWeight.bold) : null;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.end,
        children: [
          pw.SizedBox(width: 160, child: pw.Text(label, style: style)),
          pw.SizedBox(
            width: 110,
            child: pw.Text(amount, textAlign: pw.TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }

  static String _itemDescription(Map<String, Object?> item) {
    return [
      item['type'],
      item['description'],
      item['color'],
      item['size'],
    ].map(_text).where((part) => part.isNotEmpty).join(' · ');
  }

  static String _quantity(Map<String, Object?> item) {
    final sets = _number(item['sets']).toInt();
    final boxes = _number(item['boxes']).toInt();
    final values = <String>[];
    if (sets > 0) values.add('$sets sets');
    if (boxes > 0) {
      final unit = _text(item['unit']) == 'bundle' ? 'bundles' : 'boxes';
      values.add('$boxes $unit');
    }
    return values.isEmpty
        ? '${_number(item['quantity']).toInt()} ${_text(item['unit'])}'
        : values.join(' + ');
  }

  static String _formatDateTime(Object? value) {
    final timestamp = value is num ? value.toInt() : int.tryParse('$value');
    if (timestamp == null) return '';
    final instant = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final date = instant;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day/$month/${date.year} $hour:$minute';
  }

  static String _text(Object? value) => value?.toString().trim() ?? '';

  static double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }
}
