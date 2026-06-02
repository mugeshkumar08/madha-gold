import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/old_balance_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

Future<void> showEditOldBalanceDialog(
  BuildContext context, {
  required AppProvider provider,
  required OldBalanceEntry entry,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _EditOldBalanceDialog(provider: provider, entry: entry),
  );
}

Future<void> confirmAndDeleteOldBalance(
  BuildContext context, {
  required AppProvider provider,
  required OldBalanceEntry entry,
  VoidCallback? onDeleted,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete old balance'),
      content: Text(
        'Remove old balance for "${entry.customerName}"? This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.red),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  final messenger = ScaffoldMessenger.maybeOf(context);
  final err = await provider.deleteOldBalanceEntry(entry.id);
  if (!context.mounted) return;
  if (err != null) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(err),
        backgroundColor: AppColors.red.withOpacity(0.9),
        duration: Duration(seconds: err.length > 80 ? 6 : 3),
      ),
    );
    return;
  }
  onDeleted?.call();
  messenger?.showSnackBar(
    SnackBar(
      content: Text('Deleted ${entry.customerName}'),
      backgroundColor: AppColors.green.withOpacity(0.9),
      duration: const Duration(seconds: 2),
    ),
  );
}

class _EditOldBalanceDialog extends StatefulWidget {
  final AppProvider provider;
  final OldBalanceEntry entry;

  const _EditOldBalanceDialog({required this.provider, required this.entry});

  @override
  State<_EditOldBalanceDialog> createState() => _EditOldBalanceDialogState();
}

class _EditOldBalanceDialogState extends State<_EditOldBalanceDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _cashCtrl;
  late final TextEditingController _onlineCtrl;

  double _parseMoney(String s) {
    final t = s.replaceAll(RegExp(r'[^0-9.\-]'), '');
    return double.tryParse(t) ?? 0.0;
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

  double get _totalAmount =>
      _parseMoney(_cashCtrl.text) + _parseMoney(_onlineCtrl.text);

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _nameCtrl = TextEditingController(text: e.customerName);
    _phoneCtrl = TextEditingController(text: e.customerPhone);
    final initialCash = e.initialCashAmount > 0 ? e.initialCashAmount : 0.0;
    final initialOnline = e.initialOnlineAmount > 0 ? e.initialOnlineAmount : 0.0;
    var cash = initialCash;
    var online = initialOnline;
    if ((cash + online) <= 0.0001) {
      // If split is unavailable, keep full amount in cash by default.
      cash = e.totalAmount;
      online = 0;
    } else {
      final sum = cash + online;
      if ((sum - e.totalAmount).abs() > 0.01) {
        // Keep entered split ratio but normalize to current total.
        if (sum > 0) {
          final ratio = e.totalAmount / sum;
          cash = cash * ratio;
          online = online * ratio;
        }
      }
    }
    _cashCtrl = TextEditingController(text: _fmt(cash))..addListener(_onFieldChange);
    _onlineCtrl = TextEditingController(text: _fmt(online))
      ..addListener(_onFieldChange);
  }

  void _onFieldChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cashCtrl
      ..removeListener(_onFieldChange)
      ..dispose();
    _onlineCtrl
      ..removeListener(_onFieldChange)
      ..dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final cash = _parseMoney(_cashCtrl.text);
    final online = _parseMoney(_onlineCtrl.text);
    final amt = cash + online;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter customer name'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter phone number'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    if (amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter cash and/or online amount'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final err = await widget.provider.updateOldBalanceEntry(
      widget.entry.id,
      customerName: name,
      customerPhone: phone,
      amount: amt,
      cashAmount: cash,
      onlineAmount: online,
    );
    if (!mounted) return;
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
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit old balance'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Customer name *',
                hintText: 'Required',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone *',
                hintText: 'Required',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Amount (cash and/or online)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cashCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Cash',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _onlineCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Online',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Total: ₹${NumberFormat('#,##,###.##').format(_totalAmount)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
