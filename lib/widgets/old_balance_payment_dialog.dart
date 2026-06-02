import 'package:flutter/material.dart';
import '../models/old_balance_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

double parseOldBalanceMoney(String s) {
  final raw = s.trim().replaceAll(',', '').replaceAll('₹', '');
  if (raw.isEmpty) return 0;
  return double.tryParse(raw) ?? 0;
}

Future<void> showOldBalanceAddPaymentDialog(
  BuildContext context, {
  required AppProvider provider,
  required OldBalanceEntry entry,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _OldBalanceAddPaymentBody(
      parentContext: context,
      provider: provider,
      entry: entry,
    ),
  );
}

class _OldBalanceAddPaymentBody extends StatefulWidget {
  final BuildContext parentContext;
  final AppProvider provider;
  final OldBalanceEntry entry;

  const _OldBalanceAddPaymentBody({
    required this.parentContext,
    required this.provider,
    required this.entry,
  });

  @override
  State<_OldBalanceAddPaymentBody> createState() =>
      _OldBalanceAddPaymentBodyState();
}

class _OldBalanceAddPaymentBodyState extends State<_OldBalanceAddPaymentBody> {
  late final TextEditingController _cash;
  late final TextEditingController _online;

  @override
  void initState() {
    super.initState();
    _cash = TextEditingController();
    _online = TextEditingController();
  }

  @override
  void dispose() {
    _cash.dispose();
    _online.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    final cash = parseOldBalanceMoney(_cash.text);
    final online = parseOldBalanceMoney(_online.text);
    final sum = cash + online;
    if (sum <= 0) {
      final messenger = ScaffoldMessenger.maybeOf(widget.parentContext);
      messenger?.showSnackBar(
        SnackBar(
          content: const Text('Enter a cash and/or online amount'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(widget.parentContext);
    final err = await widget.provider.addOldBalancePayment(
      widget.entry.id,
      cashAmount: cash,
      onlineAmount: online,
    );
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
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add old balance payment'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _cash,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Cash',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _online,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Online',
                prefixText: '₹ ',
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
          onPressed: _onSave,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
