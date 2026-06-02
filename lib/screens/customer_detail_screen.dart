import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/customer_order.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import 'add_order_screen.dart';

class CustomerDetailScreen extends StatefulWidget {
  final String customerName;
  final String customerPhone;

  const CustomerDetailScreen({
    super.key,
    required this.customerName,
    required this.customerPhone,
  });

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppProvider>().fetchOrders();
    });
  }

  @override
  Widget build(BuildContext context) {
    final customerName = widget.customerName;
    final customerPhone = widget.customerPhone;
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final subColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor  = isDark ? AppColors.gold400       : AppColors.gold600;

    return Consumer<AppProvider>(
      builder: (context, p, _) {
        final orders = p.orders
            .where((o) =>
                o.customerName == customerName &&
                o.customerPhone == customerPhone)
            .toList();

        return Scaffold(
          backgroundColor: isDark ? AppColors.bgBase : AppColors.lBgBase,
          appBar: AppBar(
            title: Text(
              customerName,
              style: TextStyle(
                  color: goldColor,
                  fontSize: 18,
                  fontWeight: FontWeight.bold),
            ),
            backgroundColor: isDark ? AppColors.bgBase : AppColors.lBgBase,
            elevation: 0,
            iconTheme: IconThemeData(color: goldColor),
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: AppColors.gold500,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add_shopping_cart_rounded),
            label: const Text('New Order', style: TextStyle(fontWeight: FontWeight.w700)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AddOrderScreen(
                    prefillName: customerName,
                    prefillPhone: customerPhone,
                  ),
                ),
              ).then((_) {
                if (!context.mounted) return;
                context.read<AppProvider>().fetchOrders();
              });
            },
          ),
          body: orders.isEmpty

              ? Center(
                  child: Text(
                    'No orders found.',
                    style: TextStyle(color: subColor, fontSize: 14),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: orders.length,
                  itemBuilder: (ctx, i) {
                    final o     = orders[i];
                    final pName = (o.productType == 'other' &&
                            o.customProductName != null)
                        ? o.customProductName!
                        : GoldProduct.byId(o.productType).name;
                    final metal = (o.metalType).toLowerCase();
                    final isGold = metal == 'gold';
                    final isMixed = metal == 'mixed';
                    final due = o.pendingDue;
                    final isSettled = due <= 0.0001;
                    final lines = (o.orderLines ?? const <SaleLineItem>[]);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: GlassCard(
                        padding: const EdgeInsets.all(16),
                        borderColor: due > 0
                            ? AppColors.gold500.withOpacity(0.5)
                            : AppColors.green.withOpacity(0.3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Header row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '🛍️ $pName',
                                          style: TextStyle(
                                              color: textColor,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: (isMixed
                                                  ? AppColors.gold400
                                                  : (isGold ? AppColors.gold400 : Colors.blueGrey))
                                              .withOpacity(0.12),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          border: Border.all(
                                            color: (isMixed
                                                    ? AppColors.gold400
                                                    : (isGold ? AppColors.gold400 : Colors.blueGrey))
                                                .withOpacity(0.45),
                                          ),
                                        ),
                                        child: Text(
                                          isMixed ? 'Mixed' : (isGold ? 'Gold' : 'Silver'),
                                          style: TextStyle(
                                            color: isMixed
                                                ? (isDark ? AppColors.gold300 : AppColors.gold600)
                                                : (isGold
                                                    ? (isDark ? AppColors.gold300 : AppColors.gold600)
                                                    : (isDark ? Colors.blueGrey[200] : Colors.blueGrey[700])),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      DateFormat('dd MMM yyyy').format(o.date),
                                      style: TextStyle(
                                          color: subColor, fontSize: 12),
                                    ),
                                    PopupMenuButton<String>(
                                      padding: EdgeInsets.zero,
                                      icon: Icon(Icons.more_vert_rounded, color: subColor),
                                      onSelected: (v) {
                                        if (v == 'edit') {
                                          () async {
                                            final detailed =
                                                await p.getOrderForEdit(o.id);
                                            if (!context.mounted) return;
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => AddOrderScreen(
                                                  editingOrder: detailed ?? o,
                                                ),
                                              ),
                                            );
                                            if (!context.mounted) return;
                                            context.read<AppProvider>().fetchOrders();
                                          }();
                                        } else if (v == 'delete') {
                                          _confirmDeleteOrder(context, o, p);
                                        }
                                      },
                                      itemBuilder: (ctx) => [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Edit'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text(
                                            isSettled ? 'Delete (Settled)' : 'Delete',
                                            style: TextStyle(color: AppColors.red),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if ((o.billNo ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Bill: ${o.billNo}',
                                style: TextStyle(
                                    color: subColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                            if ((o.note ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                o.note!,
                                style: TextStyle(
                                  color: subColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            const SizedBox(height: 8),

                            if (lines.length > 1) ...[
                              const SizedBox(height: 4),
                              ...lines.map((l) {
                                final m = (l.metalType).toLowerCase();
                                final mLabel = m == 'silver' ? 'Silver' : 'Gold';
                                final w = l.weightGrams;
                                final right = w == null
                                    ? '$mLabel  •  ₹${NumberFormat('#,##,###').format(l.amount)}'
                                    : '$mLabel  •  ${w.toStringAsFixed(3)}g  •  ₹${NumberFormat('#,##,###').format(l.amount)}';
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          l.label,
                                          style: TextStyle(color: subColor, fontSize: 12.5),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        right,
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              const Divider(height: 18, color: Colors.white12),
                            ],

                            // Amounts
                            _row('Item Total:', '₹${NumberFormat('#,##,###').format(o.totalAmount)}', textColor, subColor),
                            const SizedBox(height: 4),
                            _row(
                              'Advance Total:',
                              '₹${NumberFormat('#,##,###').format(o.advanceCashAmount + o.advanceOnlineAmount)}',
                              AppColors.green,
                              subColor,
                            ),
                            const SizedBox(height: 4),
                            _row(
                              'Advance Split:',
                              'Cash ₹${NumberFormat('#,##,###').format(o.advanceCashAmount)}  •  Online ₹${NumberFormat('#,##,###').format(o.advanceOnlineAmount)}',
                              AppColors.green,
                              subColor,
                            ),
                            const SizedBox(height: 4),
                            if ((o.oldGoldAmount ?? 0) > 0.0001) ...[
                              _row(
                                'Old Gold:',
                                '₹${NumberFormat('#,##,###').format(o.oldGoldAmount!)}${(o.oldGoldWeight != null && (o.oldGoldWeight ?? 0) > 0.0001) ? ' (${o.oldGoldWeight}g)' : ''}',
                                AppColors.gold300,
                                subColor,
                              ),
                            ] else if ((o.oldGoldWeight ?? 0) > 0.0001) ...[
                              Text(
                                'Old Gold Weight: ${o.oldGoldWeight}g',
                                style: TextStyle(color: subColor, fontSize: 11),
                              ),
                            ],
                            if ((o.oldSilverAmount ?? 0) > 0.0001) ...[
                              const SizedBox(height: 4),
                              _row(
                                'Old Silver:',
                                '₹${NumberFormat('#,##,###').format(o.oldSilverAmount!)}${(o.oldSilverWeight != null && (o.oldSilverWeight ?? 0) > 0.0001) ? ' (${o.oldSilverWeight}g)' : ''}',
                                AppColors.gold300,
                                subColor,
                              ),
                            ] else if ((o.oldSilverWeight ?? 0) > 0.0001) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Old Silver Weight: ${o.oldSilverWeight}g',
                                style: TextStyle(color: subColor, fontSize: 11),
                              ),
                            ],

                            const Divider(height: 20, color: Colors.white12),


                            // Pending row
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Pending Balance:',
                                  style: TextStyle(
                                      color: subColor,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  due > 0
                                      ? '₹${NumberFormat('#,##,###').format(due)}'
                                      : 'Settled ✅',
                                  style: TextStyle(
                                      color: due > 0
                                          ? AppColors.red
                                          : AppColors.green,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),

                            // Settle button
                            if (due > 0) ...[
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        AppColors.gold400.withOpacity(0.15),
                                    foregroundColor: AppColors.gold400,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                  ),
                                  onPressed: () =>
                                      _showSettleDialog(context, o, p),
                                  child: const Text(
                                    'Add Payment / Settle Amount',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  Widget _row(String label, String value, Color valColor, Color subColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: subColor, fontSize: 13)),
        Text(value,
            style: TextStyle(
                color: valColor,
                fontSize: 14,
                fontWeight: FontWeight.w600)),
      ],
    );
  }

  void _confirmDeleteOrder(
    BuildContext context,
    CustomerOrder order,
    AppProvider p,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Delete this order?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'Bill: ${(order.billNo ?? '-')}  •  ₹${NumberFormat('#,##,###').format(order.totalAmount)}',
                style: TextStyle(color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.red.withOpacity(0.15),
                        foregroundColor: AppColors.red,
                        elevation: 0,
                      ),
                      onPressed: () async {
                        final err = await p.deleteOrder(order.id);
                        if (!context.mounted) return;
                        if (err != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(err),
                              backgroundColor: AppColors.red.withOpacity(0.9),
                            ),
                          );
                          return;
                        }
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Order deleted'),
                            backgroundColor: AppColors.green,
                          ),
                        );
                      },
                      child: const Text('Delete'),
                    ),
                  ),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  void _showSettleDialog(
      BuildContext context, CustomerOrder order, AppProvider p) {
    final due  = order.pendingDue;
    final cashCtrl = TextEditingController(text: due.toStringAsFixed(0));
    final onlineCtrl = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Receive Payment',
                style: TextStyle(
                    color: isDark
                        ? AppColors.textPrimary
                        : AppColors.lTextPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Pending due: ₹${NumberFormat('#,##,###').format(due)}',
                style: const TextStyle(color: AppColors.red, fontSize: 14),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: cashCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                          color: isDark
                              ? AppColors.textPrimary
                              : AppColors.lTextPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                        labelText: 'Cash',
                        prefixText: '₹ ',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: onlineCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                          color: isDark
                              ? AppColors.textPrimary
                              : AppColors.lTextPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                        labelText: 'Online',
                        prefixText: '₹ ',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.gold400,
                          foregroundColor: Colors.black),
                      onPressed: () async {
                        final cash = double.tryParse(cashCtrl.text.trim()) ?? 0;
                        final online = double.tryParse(onlineCtrl.text.trim()) ?? 0;
                        final total = cash + online;
                        if (total <= 0 || total > due) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(total <= 0
                                    ? 'Enter valid cash or online amount'
                                    : 'Entered amount is greater than due'),
                                backgroundColor: AppColors.red.withOpacity(0.9),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                          return;
                        }
                        final err = await p.settleOrderPayment(
                          order.id,
                          cashAmount: cash,
                          onlineAmount: online,
                          customerId: (order.customerId ?? '').trim().isNotEmpty
                              ? order.customerId
                              : null,
                          customerName: order.customerName.trim().isNotEmpty
                              ? order.customerName
                              : widget.customerName,
                          customerPhone: order.customerPhone.trim().isNotEmpty
                              ? order.customerPhone
                              : widget.customerPhone,
                        );
                        if (!context.mounted) return;
                        if (err != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(err),
                              backgroundColor: AppColors.red.withOpacity(0.9),
                              duration: Duration(seconds: err.length > 80 ? 6 : 3),
                            ),
                          );
                          return;
                        }
                        Navigator.pop(ctx);
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
