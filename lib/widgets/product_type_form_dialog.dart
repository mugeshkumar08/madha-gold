import 'package:flutter/material.dart';

import '../models/api_product_type.dart';

/// Owns [TextEditingController]s so they are disposed after the route is removed.
class ProductTypeFormDialog extends StatefulWidget {
  const ProductTypeFormDialog({super.key, this.existing});

  final ApiProductType? existing;

  @override
  State<ProductTypeFormDialog> createState() => _ProductTypeFormDialogState();
}

class _ProductTypeFormDialogState extends State<ProductTypeFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emojiCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _emojiCtrl = TextEditingController(text: widget.existing?.emoji ?? '📦');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emojiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return AlertDialog(
      title: Text(isNew ? 'Add product type' : 'Edit product type'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Ring',
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emojiCtrl,
              decoration: const InputDecoration(
                labelText: 'Emoji / icon',
                hintText: '💍',
              ),
              maxLength: 8,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (_nameCtrl.text, _emojiCtrl.text),
          ),
          child: Text(isNew ? 'Create' : 'Save'),
        ),
      ],
    );
  }
}
