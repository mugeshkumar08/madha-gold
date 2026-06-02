import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/api_product_type.dart';
import '../providers/app_provider.dart';
import '../widgets/product_type_form_dialog.dart';

/// Create / update / delete server product types (GET list uses same API).
class ProductTypesScreen extends StatefulWidget {
  const ProductTypesScreen({super.key});

  @override
  State<ProductTypesScreen> createState() => _ProductTypesScreenState();
}

class _ProductTypesScreenState extends State<ProductTypesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppProvider>().fetchProductTypes();
    });
  }

  Future<void> _showForm({ApiProductType? existing}) async {
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (ctx) => ProductTypeFormDialog(existing: existing),
    );

    if (result == null || !mounted) return;
    final (name, emoji) = result;

    final p = context.read<AppProvider>();
    final String? err;
    if (existing == null) {
      err = await p.createProductType(name: name, emoji: emoji);
    } else {
      err = await p.updateProductType(existing.id, name: name, emoji: emoji);
    }

    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existing == null ? 'Product type created' : 'Updated'),
        ),
      );
    }
  }

  Future<void> _confirmDelete(ApiProductType t) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete product type?'),
        content: Text(
            'Remove "${t.name}"? Sales already recorded are not changed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    final err = await context.read<AppProvider>().deleteProductType(t.id);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Product type deleted')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Product types'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: Consumer<AppProvider>(
        builder: (context, p, _) {
          final list = p.apiProductTypes;
          return RefreshIndicator(
            onRefresh: () => p.fetchProductTypes(),
            child: list.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.35,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No server product types yet.\nPull to refresh or tap Add.\n\n'
                              'Until types exist here, Sales uses built-in chips.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: isDark ? Colors.white70 : Colors.black54,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final t = list[i];
                      return Material(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        child: ListTile(
                          leading: Text(
                            t.emoji,
                            style: const TextStyle(fontSize: 28),
                          ),
                          title: Text(t.name),
                          subtitle: Text(
                            'id: ${t.id}',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white38 : Colors.black38,
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'edit') _showForm(existing: t);
                              if (v == 'delete') _confirmDelete(t);
                            },
                            itemBuilder: (ctx) => const [
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }
}
