import 'package:flutter/material.dart';
import '../models/chit_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

double parseChitMoney(String s) {
  final raw = s.trim().replaceAll(',', '').replaceAll('₹', '');
  if (raw.isEmpty) return 0;
  return double.tryParse(raw) ?? 0;
}

String _initialAmountText(double v) {
  if (v.abs() < 1e-9) return '';
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toString();
}

/// Add a chit collection with cash and/or online (sum must be positive).
Future<void> showChitAddPaymentDialog(
  BuildContext context, {
  required AppProvider provider,
  required ChitEntry entry,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _ChitAddPaymentDialogBody(
      parentContext: context,
      provider: provider,
      entry: entry,
    ),
  );
}

/// Cash + online entry. Returns `null` if cancelled.
/// When [requirePositiveTotal] is true, the sum must be positive to save.
Future<({double cash, double online})?> showChitCashOnlineAmountPicker(
  BuildContext context, {
  String title = 'Amount',
  String? subtitle,
  bool requirePositiveTotal = false,
  double initialCash = 0,
  double initialOnline = 0,
}) {
  return showDialog<({double cash, double online})?>(
    context: context,
    builder: (dialogContext) => _ChitCashOnlinePickerBody(
      parentContextForSnackBar: context,
      title: title,
      subtitle: subtitle,
      requirePositiveTotal: requirePositiveTotal,
      initialCash: initialCash,
      initialOnline: initialOnline,
    ),
  );
}

class _ChitAddPaymentDialogBody extends StatefulWidget {
  final BuildContext parentContext;
  final AppProvider provider;
  final ChitEntry entry;

  const _ChitAddPaymentDialogBody({
    required this.parentContext,
    required this.provider,
    required this.entry,
  });

  @override
  State<_ChitAddPaymentDialogBody> createState() =>
      _ChitAddPaymentDialogBodyState();
}

class _ChitAddPaymentDialogBodyState extends State<_ChitAddPaymentDialogBody> {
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
    final cash = parseChitMoney(_cash.text);
    final online = parseChitMoney(_online.text);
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
    final err = await widget.provider.addChitPayment(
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
      title: const Text('Add chit payment'),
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

class _ChitCashOnlinePickerBody extends StatefulWidget {
  final BuildContext parentContextForSnackBar;
  final String title;
  final String? subtitle;
  final bool requirePositiveTotal;
  final double initialCash;
  final double initialOnline;

  const _ChitCashOnlinePickerBody({
    required this.parentContextForSnackBar,
    required this.title,
    this.subtitle,
    required this.requirePositiveTotal,
    required this.initialCash,
    required this.initialOnline,
  });

  @override
  State<_ChitCashOnlinePickerBody> createState() =>
      _ChitCashOnlinePickerBodyState();
}

class _ChitCashOnlinePickerBodyState extends State<_ChitCashOnlinePickerBody> {
  late final TextEditingController _cash;
  late final TextEditingController _online;

  @override
  void initState() {
    super.initState();
    _cash = TextEditingController(text: _initialAmountText(widget.initialCash));
    _online =
        TextEditingController(text: _initialAmountText(widget.initialOnline));
  }

  @override
  void dispose() {
    _cash.dispose();
    _online.dispose();
    super.dispose();
  }

  void _onDone() {
    final cash = parseChitMoney(_cash.text);
    final online = parseChitMoney(_online.text);
    if (widget.requirePositiveTotal && cash + online <= 0) {
      final messenger =
          ScaffoldMessenger.maybeOf(widget.parentContextForSnackBar);
      messenger?.showSnackBar(
        SnackBar(
          content: const Text('Enter a cash and/or online amount'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    Navigator.of(context).pop((cash: cash, online: online));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.subtitle ??
                  'Pay using cash and/or online',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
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
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _onDone,
          child: const Text('Done'),
        ),
      ],
    );
  }
}
