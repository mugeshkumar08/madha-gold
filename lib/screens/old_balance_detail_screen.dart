import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/old_balance_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/old_balance_dialogs.dart';
import '../widgets/old_balance_payment_dialog.dart';

class OldBalanceDetailScreen extends StatefulWidget {
  final String oldBalanceId;
  const OldBalanceDetailScreen({super.key, required this.oldBalanceId});

  @override
  State<OldBalanceDetailScreen> createState() => _OldBalanceDetailScreenState();
}

double _repaymentAmount(Map<String, dynamic> r) {
  double pick(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  var amt = pick(r['amount']);
  if (amt <= 1e-9) amt = pick(r['cash']) + pick(r['online']);
  return amt;
}

double _repaymentPart(Map<String, dynamic> r, String key) {
  final v = r[key];
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

class _OldBalanceDetailScreenState extends State<OldBalanceDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final p = context.read<AppProvider>();
    final hasRow = p.oldBalanceEntries.any((c) => c.id == widget.oldBalanceId);
    if (!hasRow) await p.fetchOldBalances();
    if (!mounted) return;
    await p.refreshOldBalanceFromServer(widget.oldBalanceId);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.oldBalanceId;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subColor = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;

    return Consumer<AppProvider>(
      builder: (context, p, _) {
        OldBalanceEntry? entry;
        for (final e in p.oldBalanceEntries) {
          if (e.id == id) {
            entry = e;
            break;
          }
        }
        if (entry == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Old balance')),
            body: const Center(child: Text('Record not found')),
          );
        }
        final row = entry;

        return Scaffold(
          appBar: AppBar(
            title: Text(row.customerName),
            actions: [
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showEditOldBalanceDialog(
                  context,
                  provider: p,
                  entry: row,
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => confirmAndDeleteOldBalance(
                  context,
                  provider: p,
                  entry: row,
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
            onPressed: () => showOldBalanceAddPaymentDialog(
              context,
              provider: p,
              entry: row,
            ),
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
                      'Balance: ₹${NumberFormat('#,##,###').format(row.totalAmount)}',
                      style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
                    ),
                    if (row.paidAmount > 0.01) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Paid (from history): ₹${NumberFormat('#,##,###').format(row.paidAmount)}',
                        style: TextStyle(color: subColor, fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (row.customerPhone.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Phone: ${row.customerPhone}',
                          style: TextStyle(color: subColor)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text('Payment history',
                  style: TextStyle(
                      color: textColor, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 10),
              if (row.repayments.isEmpty)
                Text('No payments yet', style: TextStyle(color: subColor))
              else
                ...row.repayments.map((r) {
                  final m = Map<String, dynamic>.from(r);
                  final amount = _repaymentAmount(m);
                  final paidAt =
                      DateTime.tryParse('${m['paidAt']}') ?? row.createdAt;
                  final cash = _repaymentPart(m, 'cash');
                  final online = _repaymentPart(m, 'online');
                  final hasSplit =
                      m.containsKey('cash') || m.containsKey('online');
                  final subParts = <String>[];
                  if (hasSplit) {
                    if (cash > 0.01) {
                      subParts.add(
                          'Cash ₹${NumberFormat('#,##,###').format(cash)}');
                    }
                    if (online > 0.01) {
                      subParts.add(
                          'Online ₹${NumberFormat('#,##,###').format(online)}');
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
                                  style:
                                      TextStyle(color: subColor, fontSize: 12),
                                ),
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
                                fontWeight: FontWeight.w700),
                          ),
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
}
