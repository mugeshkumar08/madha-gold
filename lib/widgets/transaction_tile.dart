// lib/widgets/transaction_tile.dart

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../utils/amount_format.dart';

class TransactionTile extends StatelessWidget {
  final AppTransaction txn;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

  const TransactionTile({
    super.key,
    required this.txn,
    this.onDelete,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final isDark      = Theme.of(context).brightness == Brightness.dark;
    final isSale      = txn.isSale;
    final accentColor = isSale ? AppColors.green : AppColors.red;
    final cat         = txn.category;

    final bgColor     = isDark ? const Color(0x14FFFFFF) : Colors.white;
    final borderColor = isDark ? const Color(0x1AFFFFFF) : const Color(0x44D4AF37);
    final titleColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final subColor    = isDark ? AppColors.textMuted     : AppColors.lTextMuted;

    return GestureDetector(
      onTap: () => _showDetails(context),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.22 : 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
            // Colored left accent strip
            SizedBox(
              width: 4,
              height: 72,
              child: ColoredBox(color: accentColor),
            ),

            // Main content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Icon badge
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accentColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: accentColor.withOpacity(0.3)),
                      ),
                      child: Center(
                        child: Text(
                          isSale ? txn.product.emoji : cat.emoji,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Description + category + date
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            txn.description,
                            style: TextStyle(
                                color: titleColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isSale ? '🛍️ ${txn.productDisplayName}' : cat.name,
                            style: TextStyle(
                                color: subColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w500),
                          ),
                          if (_paymentChannelLabel(txn).isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              _paymentChannelLabel(txn),
                              style: TextStyle(
                                color: isDark ? AppColors.gold300 : AppColors.gold600,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          Text(
                            DateFormat('dd MMM yyyy').format(txn.date.toLocal()),
                            style: TextStyle(color: subColor, fontSize: 11),
                          ),
                          if (isSale &&
                              txn.oldGoldAmount != null &&
                              txn.oldGoldAmount! > 0) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Old Gold: ₹${formatRupeeFull(txn.oldGoldAmount!)}'
                              '${txn.oldGoldWeight != null ? ' (${txn.oldGoldWeight}g)' : ''}',
                              style: const TextStyle(
                                  color: AppColors.gold400,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                          if (isSale &&
                              txn.oldSilverAmount != null &&
                              txn.oldSilverAmount! > 0) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Old Silver: ₹${formatRupeeFull(txn.oldSilverAmount!)}'
                              '${txn.oldSilverWeight != null ? ' (${txn.oldSilverWeight}g)' : ''}',
                              style: const TextStyle(
                                  color: AppColors.gold400,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                          if (isSale && (txn.remainingAmount ?? 0).abs() > 0.01) ...[
                            const SizedBox(height: 2),
                            Text(
                              (txn.remainingAmount ?? 0) > 0
                                  ? 'Remaining due: ₹${formatRupeeFull(txn.remainingAmount ?? 0)}'
                                  : 'Give back to customer: ₹${formatRupeeFull(-(txn.remainingAmount ?? 0))}',
                              style: TextStyle(
                                color: (txn.remainingAmount ?? 0) > 0
                                    ? AppColors.red
                                    : AppColors.green,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          if (isSale &&
                              (txn.remainingAmount ?? 0).abs() <= 0.01 &&
                              (txn.remainingPayments ?? const []).isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Paid',
                              style: TextStyle(
                                color: AppColors.green,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Amount + actions
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${isSale ? '+' : '-'}₹${formatRupeeFull(txn.amount)}',
                          style: TextStyle(
                              color: accentColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 14),
                        ),
                        if (onEdit != null || onDelete != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (onEdit != null)
                                GestureDetector(
                                  onTap: onEdit,
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: AppColors.gold400.withOpacity(0.16),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: const Icon(
                                      Icons.edit_outlined,
                                      size: 14,
                                      color: AppColors.gold600,
                                    ),
                                  ),
                                ),
                              if (onEdit != null && onDelete != null)
                                const SizedBox(width: 6),
                              if (onDelete != null)
                                GestureDetector(
                                  onTap: () {
                                    // prevent tile onTap from firing
                                    _confirmDelete(context);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: AppColors.red.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 14,
                                      color: AppColors.red,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  String? _billNo() {
    final b = (txn.billNo ?? '').trim();
    if (b.isNotEmpty) return b;
    // fallback for older records where bill was typed into description
    final d = txn.description;
    final m = RegExp(r'\bBill\s+([A-Za-z0-9\-\/]+)', caseSensitive: false).firstMatch(d);
    return m?.group(1);
  }

  void _showDetails(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;
    final subColor = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor = isDark ? AppColors.gold400 : AppColors.gold600;
    final bill = _billNo();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.62,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (ctx, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141420) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: isDark ? AppColors.borderGold : AppColors.lBorderGold,
              ),
            ),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: subColor.withOpacity(0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      txn.isSale ? 'Transaction details' : 'Expense details',
                      style: TextStyle(
                        color: goldColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                    color: subColor,
                  ),
                ],
              ),
              const SizedBox(height: 10),

              _kv('Amount', '₹${formatRupeeFull(txn.amount)}', textColor, subColor),
              _kv(
                'Date',
                DateFormat('dd MMM yyyy').format(txn.date.toLocal()),
                textColor,
                subColor,
              ),
              _kv(
                'Time',
                DateFormat('hh:mm a').format(txn.createdAt.toLocal()),
                textColor,
                subColor,
              ),

              if ((bill ?? '').isNotEmpty) _kv('Bill No', bill!, textColor, subColor),

              if (txn.isSale) ...[
                _kv('Metal', (txn.metalType ?? 'gold').toUpperCase(), textColor, subColor),
                _kv('Product', txn.productDisplayName, textColor, subColor),
                if ((txn.remainingAmount ?? 0).abs() > 0.01)
                  _kv(
                    (txn.remainingAmount ?? 0) > 0
                        ? 'Remaining due'
                        : 'Give back to customer',
                    '₹${formatRupeeFull((txn.remainingAmount ?? 0).abs())}',
                    textColor,
                    subColor,
                  ),
                if ((txn.remainingAmount ?? 0).abs() <= 0.01 &&
                    (txn.remainingPayments ?? const []).isNotEmpty)
                  _kv('Status', 'Paid', textColor, subColor,
                      valueColor: AppColors.green),
                if ((txn.remainingAmount ?? 0).abs() > 0.01) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold400.withOpacity(0.18),
                        foregroundColor: goldColor,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _showReceiveRemainingDialog(
                        context,
                        remaining: txn.remainingAmount ?? 0,
                      ),
                      icon: Icon(
                        (txn.remainingAmount ?? 0) > 0
                            ? Icons.payments_rounded
                            : Icons.arrow_downward_rounded,
                        size: 18,
                      ),
                      label: Text(
                        (txn.remainingAmount ?? 0) > 0
                            ? 'Receive Payment'
                            : 'Give back to customer',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
                if ((txn.remainingPayments ?? const []).isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Payment history',
                    style: TextStyle(
                      color: goldColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...txn.remainingPayments!.reversed.map((e) {
                    final paidAt = e['paidAt']?.toString();
                    final whenRaw = paidAt != null
                        ? DateTime.tryParse(paidAt)
                        : null;
                    final when =
                        whenRaw == null ? null : whenRaw.toLocal();
                    final cash = (e['cash'] as num?)?.toDouble() ?? 0;
                    final online = (e['online'] as num?)?.toDouble() ?? 0;
                    final kind = e['kind']?.toString() ?? 'receive';
                    final prefix =
                        kind == 'give' ? 'Give back to customer' : 'Receive payment';
                    final bits = <String>[];
                    if (cash > 0) bits.add('Cash ₹${formatRupeeFull(cash)}');
                    if (online > 0) bits.add('Online ₹${formatRupeeFull(online)}');
                    final label =
                        bits.isEmpty ? '$prefix —' : '$prefix · ${bits.join(' · ')}';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              when == null
                                  ? '—'
                                  : DateFormat('dd MMM yyyy · hh:mm a')
                                      .format(when),
                              style: TextStyle(color: subColor, fontSize: 11),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            label,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                if (txn.saleLines != null && txn.saleLines!.isNotEmpty) ...[
                  for (final l in txn.saleLines!)
                    _kv(
                      l.label,
                      '₹${formatRupeeFull(l.amount)}${l.weightGrams != null ? ' · ${l.weightGrams}g' : ''}',
                      textColor,
                      subColor,
                    ),
                ] else if (txn.weightGrams != null)
                  _kv('Weight', '${txn.weightGrams!.toStringAsFixed(2)} g', textColor, subColor),
                if ((txn.cashAmount ?? 0) > 0 || (txn.onlineAmount ?? 0) > 0)
                  _kv(
                    'Payment',
                    'Cash ₹${formatRupeeFull(txn.cashAmount ?? 0)} · Online ₹${formatRupeeFull(txn.onlineAmount ?? 0)}',
                    textColor,
                    subColor,
                  ),
                if ((txn.oldGoldAmount ?? 0) > 0)
                  _kv(
                    'Old Gold',
                    '₹${formatRupeeFull(txn.oldGoldAmount ?? 0)}${txn.oldGoldWeight != null ? ' (${txn.oldGoldWeight}g)' : ''}',
                    textColor,
                    subColor,
                  ),
                if ((txn.oldSilverAmount ?? 0) > 0)
                  _kv(
                    'Old Silver',
                    '₹${formatRupeeFull(txn.oldSilverAmount ?? 0)}${txn.oldSilverWeight != null ? ' (${txn.oldSilverWeight}g)' : ''}',
                    textColor,
                    subColor,
                  ),
              ] else ...[
                _kv('Category', txn.category.name, textColor, subColor),
                _kv('Pay method', (txn.expensePayMethod ?? 'cash').toUpperCase(), textColor, subColor),
              ],

              if (txn.description.trim().isNotEmpty)
                _kv('Note', txn.description, textColor, subColor),
            ],
          ),
        ),
      ),
    );
  }

  double _parseMoneyField(String raw) {
    final t = raw.trim().replaceAll(',', '').replaceAll('₹', '').trim();
    return double.tryParse(t) ?? 0;
  }

  Future<void> _showReceiveRemainingDialog(
    BuildContext context, {
    required double remaining,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cashCtrl = TextEditingController();
    final onlineCtrl = TextEditingController();
    final collect = remaining > 0;
    final cap = remaining.abs();
    final provider = context.read<AppProvider>();

    Future<void> showErrorDialog(String message) async {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dCtx) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
          title: Text(
            'Payment',
            style: TextStyle(
              color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            message,
            style: TextStyle(
              color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: Text('OK', style: TextStyle(color: AppColors.gold600)),
            ),
          ],
        ),
      );
    }

    final saving = <bool>[false];

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) => Dialog(
            backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    collect ? 'Receive Payment' : 'Give back to customer',
                    style: TextStyle(
                      color: isDark
                          ? AppColors.textPrimary
                          : AppColors.lTextPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    collect
                        ? 'Remaining due: ₹${formatRupeeFull(remaining)}'
                        : 'Give back to customer: ₹${formatRupeeFull(cap)}',
                    style: TextStyle(
                      color: collect ? AppColors.red : AppColors.green,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: cashCtrl,
                          enabled: !saving[0],
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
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
                          enabled: !saving[0],
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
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
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed:
                              saving[0] ? null : () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold400,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: saving[0]
                              ? null
                              : () async {
                                  final cash = _parseMoneyField(cashCtrl.text);
                                  final online =
                                      _parseMoneyField(onlineCtrl.text);
                                  final total = cash + online;
                                  if (total <= 0 || total - cap > 0.01) {
                                    await showErrorDialog(
                                      total <= 0
                                          ? 'Enter cash or online amount.'
                                          : 'Entered amount is greater than ${collect ? "remaining due" : "give back amount"}.',
                                    );
                                    return;
                                  }
                                  saving[0] = true;
                                  setDialogState(() {});
                                  final ok =
                                      await provider.receiveRemainingPayment(
                                    txn.id,
                                    cashAmount: cash,
                                    onlineAmount: online,
                                  );
                                  if (!ctx.mounted) return;
                                  saving[0] = false;
                                  setDialogState(() {});
                                  if (!ok) {
                                    final err = provider.lastApiError
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                        ? provider.lastApiError!.trim()
                                        : 'Could not save payment. Check connection or try again.';
                                    await showErrorDialog(err);
                                    return;
                                  }
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                          child: saving[0]
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static Widget _kv(String k, String v, Color textColor, Color subColor,
      {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              k,
              style: TextStyle(
                color: subColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(
                color: valueColor ?? textColor,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🗑️', style: TextStyle(fontSize: 36)),
              const SizedBox(height: 12),
              Text(
                'Delete Transaction',
                style: TextStyle(
                    color: isDark
                        ? AppColors.textPrimary
                        : AppColors.lTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 17),
              ),
              const SizedBox(height: 8),
              Text(
                '"${txn.description}"?\nThis cannot be undone.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: isDark
                        ? AppColors.textSecondary
                        : AppColors.lTextSecondary,
                    fontSize: 13),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                            color: isDark
                                ? AppColors.borderGlass
                                : AppColors.lBorderGlass),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.red.withOpacity(0.15),
                        foregroundColor: AppColors.red,
                        elevation: 0,
                        side: BorderSide(color: AppColors.red.withOpacity(0.4)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) onDelete?.call();
  }

  /// Cash / Online channel for list display (user asked "cad" → cash).
  static String _paymentChannelLabel(AppTransaction txn) {
    if (txn.isExpense) {
      final m = txn.expensePayMethod ?? 'cash';
      return m == 'online' ? 'Online' : 'Cash';
    }
    if (!txn.isSale) return '';

    final c = txn.cashAmount;
    final o = txn.onlineAmount;
    if (c != null || o != null) {
      final cash = c ?? 0;
      final online = o ?? 0;
      if (cash > 0 && online > 0) {
        return 'Cash ₹${formatRupeeFull(cash)} · Online ₹${formatRupeeFull(online)}';
      }
      if (online > 0 && cash <= 0) return 'Online';
      if (cash > 0 && online <= 0) return 'Cash';
      return '';
    }
    return 'Cash';
  }
}
