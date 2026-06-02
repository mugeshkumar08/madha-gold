import 'package:flutter/material.dart';
import '../models/chit_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

/// Edit name and phone for a chit.
Future<void> showEditChitDialog(
  BuildContext context, {
  required AppProvider provider,
  required ChitEntry entry,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _EditChitDialog(provider: provider, entry: entry),
  );
}

Future<void> confirmAndDeleteChit(
  BuildContext context, {
  required AppProvider provider,
  required ChitEntry entry,
  VoidCallback? onDeleted,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete chit'),
      content: Text(
        'Remove chit for "${entry.customerName}"? This cannot be undone.',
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
  final err = await provider.deleteChitEntry(entry.id);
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

class _EditChitDialog extends StatefulWidget {
  final AppProvider provider;
  final ChitEntry entry;

  const _EditChitDialog({required this.provider, required this.entry});

  @override
  State<_EditChitDialog> createState() => _EditChitDialogState();
}

class _EditChitDialogState extends State<_EditChitDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _nameCtrl = TextEditingController(text: e.customerName);
    _phoneCtrl = TextEditingController(text: e.customerPhone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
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
    final err = await widget.provider.updateChitEntry(
      widget.entry.id,
      customerName: name,
      customerPhone: phone,
      amount: widget.entry.totalAmount,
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
      title: const Text('Edit chit'),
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
