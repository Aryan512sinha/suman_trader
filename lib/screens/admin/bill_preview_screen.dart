import '../../services/billing_calculations.dart';
import 'package:intl/intl.dart';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../design/st_widgets.dart';
import '../../design/st_tokens.dart';
import '../../db/billing_repository.dart';
import '../../services/bill_pdf_service.dart';
import '../../services/bill_share_service.dart';
import '../../theme/app_colors.dart';
import 'shop_details_screen.dart';

class BillPreviewScreen extends StatefulWidget {
  const BillPreviewScreen({super.key, required this.billId});

  final int billId;

  @override
  State<BillPreviewScreen> createState() => _BillPreviewScreenState();
}

class _BillPreviewScreenState extends State<BillPreviewScreen> {
  final BillingRepository _repository = BillingRepository();
  final BillPdfService _pdfService = BillPdfService();
  final BillShareService _shareService = BillShareService();
  late Future<_BillPreviewData> _data;

  @override
  void initState() {
    super.initState();
    _data = _loadBill();
  }

  Future<_BillPreviewData> _loadBill() async {
    final bill = await _repository.getBill(widget.billId);
    if (bill == null) throw StateError('Bill #${widget.billId} was not found.');
    final items = await _repository.getBillItems(widget.billId);
    final cached = await _repository.getCachedShopProfile();
    final profile = cached ?? await _repository.getShopProfile();
    if (cached != null) {
      _repository.getShopProfile().catchError((Object error) {
        debugPrint('[billing] Could not refresh shop details: $error');
        return cached;
      });
    }
    final bytes = await _pdfService.buildBillPdf(
      bill: bill,
      items: items,
      shopProfile: profile,
    );
    return _BillPreviewData(
      bill: bill,
      pdfBytes: bytes,
    );
  }

  Future<void> _editShopDetails() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ShopDetailsScreen()),
    );
    if (!mounted) return;
    setState(() => _data = _loadBill());
  }

  Future<void> _share(_BillPreviewData data) async {
    try {
      await _shareService.shareBillPdf(
        billId: widget.billId,
        pdfBytes: data.pdfBytes,
        total: _number(data.bill['total']) + _number(data.bill['transportation_charge']) + _number(data.bill['packing_charge']),
        due: _number(data.bill['due_amount']),
      );
    } catch (error) {
      if (mounted) _showMessage('Could not share bill: $error');
    }
  }

  Future<void> _print(_BillPreviewData data) async {
    try {
      await _shareService.printBill(data.pdfBytes);
    } catch (error) {
      if (mounted) _showMessage('Could not print bill: $error');
    }
  }

  Future<void> _whatsApp(_BillPreviewData data) async {
    final phone = data.bill['phone']?.toString().trim() ?? '';
    if (phone.isEmpty) {
      _showMessage(
          'This customer has no phone number. Sharing the PDF instead.');
      await _share(data);
      return;
    }
    final total = formatIndianMoney(
      _number(data.bill['total']) + _number(data.bill['transportation_charge']) + _number(data.bill['packing_charge']),
      useRupeeSymbol: false,
    );
    final due = formatIndianMoney(
      _number(data.bill['due_amount']),
      useRupeeSymbol: false,
    );
    try {
      await _shareService.openWhatsAppChat(
        phone,
        'Bill #${widget.billId} - Total $total - Due $due',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not open WhatsApp: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: STHeader(
        eyebrow: 'Admin',
        showBack: true,
        title: 'Bill #${widget.billId}',
        actions: [
          STHeaderAction(
            onPressed: _editShopDetails,
            tooltip: 'Edit shop details',
            icon: Icons.storefront_outlined,
          ),
        ],
      ),
      body: FutureBuilder<_BillPreviewData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
                child: Text('Could not load bill: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return Column(
            children: [
              if (data.bill['will_pay_on'] case final int expected)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                      'Expected date: ${DateFormat.yMMMd().format(kolkataDate(DateTime.fromMillisecondsSinceEpoch(expected)))}'),
                ),
              Expanded(
                child: PdfPreview(
                  build: (_) async => data.pdfBytes,
                  pdfFileName: 'Bill-${widget.billId}.pdf',
                ),
              ),
              ColoredBox(
                  color: STTokens.surface,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _print(data),
                            icon: const Icon(Icons.print),
                            label: const Text('Print'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _share(data),
                            icon: const Icon(Icons.share),
                            label: const Text('Share on WhatsApp'),
                          ),
                          PopupMenuButton<bool>(
                            tooltip: 'More receipt actions',
                            onSelected: (contactCustomer) {
                              if (contactCustomer) {
                                _whatsApp(data);
                              } else {
                                _share(data);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: true,
                                child: Text('WhatsApp this customer'),
                              ),
                              PopupMenuItem(
                                  value: false, child: Text('Save PDF')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}

class _BillPreviewData {
  const _BillPreviewData({
    required this.bill,
    required this.pdfBytes,
  });

  final Map<String, Object?> bill;
  final Uint8List pdfBytes;
}
