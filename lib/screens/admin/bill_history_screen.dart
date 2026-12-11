import 'package:material_ui/material_ui.dart';

import '../../db/billing_repository.dart';
import '../../services/bill_pdf_service.dart';
import '../../theme/app_colors.dart';
import 'bill_preview_screen.dart';

class BillHistoryScreen extends StatefulWidget {
  const BillHistoryScreen({super.key});

  @override
  State<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends State<BillHistoryScreen> {
  final BillingRepository _repository = BillingRepository();
  late Future<List<Map<String, Object?>>> _bills;

  @override
  void initState() {
    super.initState();
    _bills = _repository.getRecentBills();
  }

  String _date(Object? value) {
    final timestamp = value is num ? value.toInt() : int.tryParse('$value');
    if (timestamp == null) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        backgroundColor: AppColors.darkGreen,
        foregroundColor: Colors.white,
        title: const Text('Bill history'),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _bills,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Could not load bill history: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final bills = snapshot.data!;
          if (bills.isEmpty) {
            return const Center(child: Text('No bills yet.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: bills.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final bill = bills[index];
              final id = bill['id'] as int;
              final total = _number(bill['total']);
              final due = _number(bill['due_amount']);
              return Card(
                color: AppColors.surfaceWhite,
                child: ListTile(
                  title: Text(
                    'Bill #$id · ${bill['customer_name'] ?? 'Customer'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${_date(bill['created_at'])} · '
                    'Total ${formatIndianMoney(total)} · '
                    'Due ${formatIndianMoney(due)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BillPreviewScreen(billId: id),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
