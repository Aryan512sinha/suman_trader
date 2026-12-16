import '../../services/billing_calculations.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/st_tokens.dart';
import '../../design/st_widgets.dart';
import '../../db/billing_repository.dart';
import '../../theme/app_colors.dart';
import 'bill_preview_screen.dart';

class BillHistoryScreen extends StatefulWidget {
  const BillHistoryScreen({super.key, this.wholesalerId});

  final int? wholesalerId;

  @override
  State<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends State<BillHistoryScreen> {
  final BillingRepository _repository = BillingRepository();
  late Future<List<Map<String, Object?>>> _bills;

  @override
  void initState() {
    super.initState();
    _bills = _repository.getRecentBills(wholesalerId: widget.wholesalerId);
  }

  String _date(Object? value, {bool kolkata = false}) {
    final timestamp = value is num ? value.toInt() : int.tryParse('$value');
    if (timestamp == null) return '';
    final instant = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final date = kolkata ? kolkataDate(instant) : instant;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  Future<void> _confirmDelete(int billId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete bill?'),
        content: const Text(
          'This removes the bill and its income, and restores the sold stock. '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: STTokens.danger,
              foregroundColor: STTokens.surface,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _repository.deleteBill(billId);
      if (!mounted) return;
      setState(() {
        _bills = _repository.getRecentBills(wholesalerId: widget.wholesalerId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bill deleted; stock restored and income updated.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete bill: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: const STHeader(
        eyebrow: 'Admin',
        showBack: true,
        title: 'Bill history',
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
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                            '${_date(bill['created_at'])} · ${formatIndianMoney(total)}'),
                        if (bill['will_pay_on'] case final int expected)
                          Text('Expected: ${_date(expected, kolkata: true)}'),
                        STBadge(
                          label: due > 0
                              ? 'Due ${formatIndianMoney(due)}'
                              : 'Paid',
                          tone: due > 0
                              ? STBadgeTone.warning
                              : STBadgeTone.success,
                        ),
                      ],
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Delete bill',
                        icon: const Icon(Icons.delete_outline),
                        color: STTokens.danger,
                        onPressed: () => _confirmDelete(id),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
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
