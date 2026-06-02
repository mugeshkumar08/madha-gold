import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/chit_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/chit_payment_dialog.dart';
import '../widgets/chit_customer_dialogs.dart';

class ChitDetailScreen extends StatefulWidget {
  final String chitId;
  const ChitDetailScreen({super.key, required this.chitId});

  @override
  State<ChitDetailScreen> createState() => _ChitDetailScreenState();
}

double _chitRepaymentAmount(Map<String, dynamic> r) {
  double pick(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  var amt = pick(r['amount']);
  if (amt <= 1e-9) amt = pick(r['cash']) + pick(r['online']);
  return amt;
}

double _chitRepaymentPart(Map<String, dynamic> r, String key) {
  final v = r[key];
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

class _ChitDetailScreenState extends State<ChitDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reloadChitFromApi());
  }

  Future<void> _reloadChitFromApi() async {
    if (!mounted) return;
    final p = context.read<AppProvider>();
    final hasRow = p.chitEntries.any((c) => c.id == widget.chitId);
    if (!hasRow) await p.fetchChits();
    if (!mounted) return;
    await p.refreshChitFromServer(widget.chitId);
  }

  @override
  Widget build(BuildContext context) {
    final chitId = widget.chitId;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subColor = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;

    return Consumer<AppProvider>(
      builder: (context, p, _) {
        ChitEntry? entry;
        for (final e in p.chitEntries) {
          if (e.id == chitId) {
            entry = e;
            break;
          }
        }
        if (entry == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Chit Detail')),
            body: const Center(child: Text('Chit not found')),
          );
        }
        final chit = entry;

        return Scaffold(
          appBar: AppBar(
            title: Text(chit.customerName),
            actions: [
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showEditChitDialog(
                  context,
                  provider: p,
                  entry: chit,
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => confirmAndDeleteChit(
                  context,
                  provider: p,
                  entry: chit,
                  onDeleted: () {
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: AppColors.gold500,
            foregroundColor: Colors.white,
            onPressed: () => _showChitPaymentDialog(context, p, chit),
            icon: const Icon(Icons.payments_rounded),
            label: const Text('Add Payment'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Collected: ₹${NumberFormat('#,##,###').format(chit.paidAmount)}',
                        style: TextStyle(color: textColor, fontWeight: FontWeight.w700)),
                    if (chit.totalAmount > 0.01) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Target: ₹${NumberFormat('#,##,###').format(chit.totalAmount)}',
                        style: TextStyle(color: subColor, fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (chit.customerPhone.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Phone: ${chit.customerPhone}', style: TextStyle(color: subColor)),
                    ],
                    if (chit.monthlyAmount != null && chit.monthlyAmount! > 0) ...[
                      const SizedBox(height: 6),
                      Text('Monthly: ₹${NumberFormat('#,##,###').format(chit.monthlyAmount!)}',
                          style: TextStyle(color: subColor)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text('Payment History',
                  style: TextStyle(color: textColor, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 10),
              if (chit.repayments.isEmpty)
                Text('No payments yet', style: TextStyle(color: subColor))
              else
                ...chit.repayments.map((r) {
                  final row = Map<String, dynamic>.from(r);
                  final amount = _chitRepaymentAmount(row);
                  final paidAt =
                      DateTime.tryParse('${row['paidAt']}') ?? chit.createdAt;
                  final cash = _chitRepaymentPart(row, 'cash');
                  final online = _chitRepaymentPart(row, 'online');
                  final hasSplit =
                      row.containsKey('cash') || row.containsKey('online');
                  final cashV = cash;
                  final onlineV = online;
                  final subParts = <String>[];
                  if (hasSplit) {
                    if (cashV > 0.01) {
                      subParts.add(
                          'Cash ₹${NumberFormat('#,##,###').format(cashV)}');
                    }
                    if (onlineV > 0.01) {
                      subParts.add(
                          'Online ₹${NumberFormat('#,##,###').format(onlineV)}');
                    }
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    DateFormat('dd MMM yyyy, hh:mm a')
                                        .format(paidAt),
                                    style: TextStyle(
                                        color: subColor, fontSize: 12)),
                                if (subParts.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    subParts.join(' · '),
                                    style: TextStyle(
                                        color: subColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Text(
                              '₹${NumberFormat('#,##,###').format(amount)}',
                              style: const TextStyle(
                                  color: AppColors.green,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  void _showChitPaymentDialog(BuildContext context, AppProvider p, ChitEntry entry) {
    showChitAddPaymentDialog(context, provider: p, entry: entry);
  }
}
