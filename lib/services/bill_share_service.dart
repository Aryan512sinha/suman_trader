import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bill_pdf_service.dart';

String normalizeWhatsAppPhone(String phone) {
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length == 10) digits = '91$digits';
  return digits;
}

class BillShareService {
  Future<void> printBill(Uint8List pdfBytes) {
    return Printing.layoutPdf(onLayout: (_) async => pdfBytes);
  }

  Future<void> shareBillPdf({
    required int billId,
    required Uint8List pdfBytes,
    required num total,
    required num due,
  }) async {
    final directory = await getTemporaryDirectory();
    final file =
        File('${directory.path}${Platform.pathSeparator}Bill-$billId.pdf');
    await file.writeAsBytes(pdfBytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      text: 'Bill #$billId - Total '
          '${formatIndianMoney(total, useRupeeSymbol: false)} - Due '
          '${formatIndianMoney(due, useRupeeSymbol: false)}',
    );
  }

  Future<void> openWhatsAppChat(String phone, String message) async {
    final number = normalizeWhatsAppPhone(phone);
    if (number.isEmpty) throw ArgumentError('Customer phone is empty.');
    final uri = Uri.https('wa.me', '/$number', {'text': message});
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) throw StateError('WhatsApp could not be opened.');
  }
}
