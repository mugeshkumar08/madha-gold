import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/chit_entry.dart';
import '../models/old_balance_entry.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/chit_payment_dialog.dart';
import '../widgets/chit_customer_dialogs.dart';
import 'customer_detail_screen.dart';
import 'add_order_screen.dart';
import 'chit_detail_screen.dart';
import 'old_balance_detail_screen.dart';
import '../widgets/old_balance_dialogs.dart';
import '../widgets/old_balance_payment_dialog.dart'
    show parseOldBalanceMoney, showOldBalanceAddPaymentDialog;
import '../utils/api_date_parse.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  int _mode = 0; // 0 = orders, 1 = chit, 2 = old balance, 3 = self transfer
  int _ordersPage = 0;
  int _chitPage = 0;
  int _oldBalancePage = 0;
  int _selfTransferPage = 0;
  static const int _listPageSize = 10;
  static const int _selfTransferPageSize = 10;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {
          _ordersPage = 0;
          _chitPage = 0;
          _oldBalancePage = 0;
          _selfTransferPage = 0;
        }));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AppProvider>();
      p.fetchOrders();
      p.fetchChits();
      p.fetchOldBalances();
      p.fetchSelfBalanceTransferHistory();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final subColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor  = isDark ? AppColors.gold400       : AppColors.gold600;

    return Consumer<AppProvider>(
      builder: (context, p, _) {
        final q = _searchCtrl.text.trim().toLowerCase();
        final customers = p.uniqueCustomers.where((c) {
          if (q.isEmpty) return true;
          final name = (c['name'] as String? ?? '').toLowerCase();
          final phone = (c['phone'] as String? ?? '').toLowerCase();
          return name.contains(q) || phone.contains(q);
        }).toList();

        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: AppColors.gold500,
            foregroundColor: Colors.white,
            icon: Icon(_mode == 0
                ? Icons.add_shopping_cart_rounded
                : _mode == 1
                    ? Icons.savings_rounded
                    : _mode == 2
                        ? Icons.account_balance_wallet_rounded
                        : Icons.swap_horiz_rounded),
            label: Text(
              _mode == 0
                  ? 'Add Order'
                  : _mode == 1
                      ? 'Add Chit'
                      : _mode == 2
                          ? 'Add Old Balance'
                          : 'Transfer',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onPressed: () {
              if (_mode == 0) {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddOrderScreen()),
                ).then((_) {
                  if (!context.mounted) return;
                  final pr = context.read<AppProvider>();
                  pr.fetchOrders();
                  pr.fetchChits();
                  pr.fetchOldBalances();
                });
              } else if (_mode == 1) {
                _showAddChitDialog(context, p);
              } else if (_mode == 2) {
                _showAddOldBalanceDialog(context, p);
              } else {
                _showSelfTransferDialog(context, p);
              }
            },
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: const Text('Orders'),
                        ),
                        selected: _mode == 0,
                        onSelected: (_) => setState(() {
                          _mode = 0;
                          _ordersPage = 0;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: const Text('Chit'),
                        ),
                        selected: _mode == 1,
                        onSelected: (_) => setState(() {
                          _mode = 1;
                          _chitPage = 0;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: const Text('Old Bal.'),
                        ),
                        selected: _mode == 2,
                        onSelected: (_) => setState(() {
                          _mode = 2;
                          _oldBalancePage = 0;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: const Text('Self Transcation'),
                        ),
                        selected: _mode == 3,
                        onSelected: (_) => setState(() {
                          _mode = 3;
                          _selfTransferPage = 0;
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              if (_mode == 0 || _mode == 1 || _mode == 2)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    controller: _searchCtrl,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: _mode == 0
                          ? 'Search by name or mobile number'
                          : _mode == 1
                              ? 'Search chit by name or mobile number'
                              : 'Search old balance by name or mobile',
                    ),
                  ),
                ),
              Expanded(
                child: _mode == 0
                    ? _buildOrdersList(customers, textColor, subColor, goldColor)
                    : _mode == 1
                        ? _buildChitList(
                            p.chitEntries.where((e) {
                              if (q.isEmpty) return true;
                              final name = e.customerName.toLowerCase();
                              final phone = e.customerPhone.toLowerCase();
                              return name.contains(q) || phone.contains(q);
                            }).toList(),
                            textColor,
                            subColor,
                            goldColor,
                          )
                        : _mode == 2
                            ? _buildOldBalanceList(
                                p.oldBalanceEntries.where((e) {
                                  if (q.isEmpty) return true;
                                  final name = e.customerName.toLowerCase();
                                  final phone = e.customerPhone.toLowerCase();
                                  return name.contains(q) || phone.contains(q);
                                }).toList(),
                                textColor,
                                subColor,
                                goldColor,
                              )
                            : _buildSelfTransferList(
                                p,
                                textColor,
                                subColor,
                                goldColor,
                              ),
              ),
            ],
          ),
        );
      },
    );
  }

  (int safePage, int totalPages, int start, int end) _pageBounds(
    int totalItems,
    int currentPage,
    int pageSize,
  ) {
    final totalPages = (totalItems / pageSize).ceil();
    final safe = totalPages == 0
        ? 0
        : (currentPage >= totalPages ? totalPages - 1 : currentPage);
    final start = safe * pageSize;
    final end = (start + pageSize) > totalItems ? totalItems : (start + pageSize);
    return (safe, totalPages, start, end);
  }

  Widget _buildPager({
    required int safePage,
    required int totalPages,
    required int start,
    required int end,
    required int totalItems,
    required Color textColor,
    required Color subColor,
    required void Function(int nextPage) onPageChange,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing ${start + 1}-$end of $totalItems',
              style: TextStyle(color: subColor, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            onPressed: safePage > 0 ? () => onPageChange(safePage - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            '${safePage + 1}/$totalPages',
            style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
          ),
          IconButton(
            onPressed: safePage < (totalPages - 1)
                ? () => onPageChange(safePage + 1)
                : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersList(
    List<Map<String, dynamic>> customers,
    Color textColor,
    Color subColor,
    Color goldColor,
  ) {
    if (customers.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('👥', style: TextStyle(fontSize: 48)),
            const SizedBox(height: 16),
            Text(
              _searchCtrl.text.trim().isEmpty
                  ? 'No customers yet.\nAdd an order to track customers!'
                  : 'No customers found.\nTry a different name or mobile number.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: subColor,
                fontSize: 13,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }

    final b = _pageBounds(customers.length, _ordersPage, _listPageSize);
    final safePage = b.$1;
    final totalPages = b.$2;
    final start = b.$3;
    final end = b.$4;
    if (safePage != _ordersPage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _ordersPage = safePage);
      });
    }
    final pageCustomers = customers.sublist(start, end);

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            itemCount: pageCustomers.length,
            itemBuilder: (ctx, i) {
              final c = pageCustomers[i];
              final pending = c['pendingDue'] as double;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CustomerDetailScreen(
                          customerName: c['name'] as String,
                          customerPhone: c['phone'] as String,
                        ),
                      ),
                    );
                  },
                  child: GlassCard(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: AppColors.gold400.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: AppColors.gold400.withOpacity(0.3)),
                          ),
                          child: Center(
                            child: Text(
                              (c['name'] as String).isNotEmpty
                                  ? (c['name'] as String)[0].toUpperCase()
                                  : '👤',
                              style: TextStyle(
                                color: goldColor,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c['name'] as String,
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              if ((c['phone'] as String).isNotEmpty)
                                Text('📞 ${c['phone']}',
                                    style: TextStyle(color: subColor, fontSize: 12)),
                              Text('Orders: ${c['totalOrders']}',
                                  style: TextStyle(color: subColor, fontSize: 12)),
                              Text(
                                'Net Amount: ₹${NumberFormat('#,##,###').format((c['amountAfterAdvance'] ?? c['totalAmount']) as double)}',
                                style: TextStyle(color: subColor, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (pending > 0) ...[
                              const Text(
                                'Due Amount',
                                style: TextStyle(
                                    color: AppColors.red,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600),
                              ),
                              Text(
                                '₹${NumberFormat('#,##,###').format(pending)}',
                                style: const TextStyle(
                                    color: AppColors.red,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold),
                              ),
                            ] else ...[
                              const Text(
                                'Settled ✅',
                                style: TextStyle(
                                    color: AppColors.green,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        _buildPager(
          safePage: safePage,
          totalPages: totalPages,
          start: start,
          end: end,
          totalItems: customers.length,
          textColor: textColor,
          subColor: subColor,
          onPageChange: (next) => setState(() => _ordersPage = next),
        ),
      ],
    );
  }

  /// Card shows collected [paidAmount]; if a target [totalAmount] is set, show paid / target.
  String _chitCardAmountLine(ChitEntry e) {
    final fmt = NumberFormat('#,##,###');
    final paid = e.paidAmount;
    final target = e.totalAmount;
    if (target > 0.01) {
      return 'Amt ₹${fmt.format(paid)} / ₹${fmt.format(target)}';
    }
    return 'Amt ₹${fmt.format(paid)}';
  }

  Widget _buildChitList(
    List<ChitEntry> entries,
    Color textColor,
    Color subColor,
    Color goldColor,
  ) {
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No chit entries yet.\nTap Add Chit to create one.',
          textAlign: TextAlign.center,
          style: TextStyle(color: subColor, fontSize: 13, fontStyle: FontStyle.italic),
        ),
      );
    }
    final b = _pageBounds(entries.length, _chitPage, _listPageSize);
    final safePage = b.$1;
    final totalPages = b.$2;
    final start = b.$3;
    final end = b.$4;
    if (safePage != _chitPage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _chitPage = safePage);
      });
    }
    final pageEntries = entries.sublist(start, end);

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      itemCount: pageEntries.length,
      itemBuilder: (ctx, i) {
        final e = pageEntries[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ChitDetailScreen(chitId: e.id)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: AppColors.gold400.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                    color: AppColors.gold400.withOpacity(0.3)),
                              ),
                              child: Center(
                                child: Text(
                                  e.customerName.isNotEmpty
                                      ? e.customerName[0].toUpperCase()
                                      : '👤',
                                  style: TextStyle(
                                      color: goldColor,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(e.customerName,
                                      style: TextStyle(
                                          color: textColor,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700)),
                                  if (e.customerPhone.isNotEmpty)
                                    Text('📞 ${e.customerPhone}',
                                        style: TextStyle(
                                            color: subColor, fontSize: 12)),
                                  Text(
                                      DateFormat('dd MMM yyyy')
                                          .format(e.createdAt),
                                      style: TextStyle(
                                          color: subColor, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, color: subColor),
                          onSelected: (v) {
                            final pr = context.read<AppProvider>();
                            if (v == 'edit') {
                              showEditChitDialog(context,
                                  provider: pr, entry: e);
                            } else if (v == 'delete') {
                              confirmAndDeleteChit(context,
                                  provider: pr, entry: e);
                            }
                          },
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete',
                                style: TextStyle(color: AppColors.red),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          _chitCardAmountLine(e),
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              color: AppColors.gold500,
                              fontSize: 14,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: () => _showChitPaymentDialog(
                          context, context.read<AppProvider>(), e),
                      icon: const Icon(Icons.payments_rounded, size: 16),
                      label: const Text('Add Amount'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold500.withOpacity(0.15),
                        foregroundColor: AppColors.gold500,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
        ),
        _buildPager(
          safePage: safePage,
          totalPages: totalPages,
          start: start,
          end: end,
          totalItems: entries.length,
          textColor: textColor,
          subColor: subColor,
          onPageChange: (next) => setState(() => _chitPage = next),
        ),
      ],
    );
  }

  void _showChitPaymentDialog(BuildContext context, AppProvider p, ChitEntry entry) {
    showChitAddPaymentDialog(context, provider: p, entry: entry);
  }

  void _showAddChitDialog(BuildContext context, AppProvider p) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _AddChitDialog(provider: p),
    );
  }

  void _showOldBalancePaymentDialog(
      BuildContext context, AppProvider p, OldBalanceEntry entry) {
    showOldBalanceAddPaymentDialog(context, provider: p, entry: entry);
  }

  void _showAddOldBalanceDialog(BuildContext context, AppProvider p) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _AddOldBalanceDialog(provider: p),
    );
  }

  void _showSelfTransferDialog(BuildContext context, AppProvider p) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _SelfTransferDialog(provider: p),
    );
  }

  Widget _buildOldBalanceList(
    List<OldBalanceEntry> entries,
    Color textColor,
    Color subColor,
    Color goldColor,
  ) {
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No old balance entries yet.\nTap Add Old Balance to create one.',
          textAlign: TextAlign.center,
          style: TextStyle(color: subColor, fontSize: 13, fontStyle: FontStyle.italic),
        ),
      );
    }
    final fmt = NumberFormat('#,##,###');
    final b = _pageBounds(entries.length, _oldBalancePage, _listPageSize);
    final safePage = b.$1;
    final totalPages = b.$2;
    final start = b.$3;
    final end = b.$4;
    if (safePage != _oldBalancePage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _oldBalancePage = safePage);
      });
    }
    final pageEntries = entries.sublist(start, end);

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      itemCount: pageEntries.length,
      itemBuilder: (ctx, i) {
        final e = pageEntries[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                OldBalanceDetailScreen(oldBalanceId: e.id),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: AppColors.gold400.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                    color: AppColors.gold400.withOpacity(0.3)),
                              ),
                              child: Center(
                                child: Text(
                                  e.customerName.isNotEmpty
                                      ? e.customerName[0].toUpperCase()
                                      : '👤',
                                  style: TextStyle(
                                      color: goldColor,
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(e.customerName,
                                      style: TextStyle(
                                          color: textColor,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700)),
                                  if (e.customerPhone.isNotEmpty)
                                    Text('📞 ${e.customerPhone}',
                                        style: TextStyle(
                                            color: subColor, fontSize: 12)),
                                  Text(
                                      DateFormat('dd MMM yyyy')
                                          .format(e.createdAt),
                                      style: TextStyle(
                                          color: subColor, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, color: subColor),
                          onSelected: (v) {
                            final pr = context.read<AppProvider>();
                            if (v == 'edit') {
                              showEditOldBalanceDialog(context,
                                  provider: pr, entry: e);
                            } else if (v == 'delete') {
                              confirmAndDeleteOldBalance(context,
                                  provider: pr, entry: e);
                            }
                          },
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete',
                                style: TextStyle(color: AppColors.red),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '₹${fmt.format(e.totalAmount)}',
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              color: AppColors.gold500,
                              fontSize: 14,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: () => _showOldBalancePaymentDialog(
                          context, context.read<AppProvider>(), e),
                      icon: const Icon(Icons.payments_rounded, size: 16),
                      label: const Text('Add Payment'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.gold500.withOpacity(0.15),
                        foregroundColor: AppColors.gold500,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
        ),
        _buildPager(
          safePage: safePage,
          totalPages: totalPages,
          start: start,
          end: end,
          totalItems: entries.length,
          textColor: textColor,
          subColor: subColor,
          onPageChange: (next) => setState(() => _oldBalancePage = next),
        ),
      ],
    );
  }

  double _asDouble(Map<String, dynamic> map, String key) {
    final v = map[key];
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? ''}') ?? 0;
  }

  String _asString(Map<String, dynamic> map, String key, {String fallback = ''}) {
    final v = map[key];
    if (v == null) return fallback;
    final s = v.toString().trim();
    return s.isEmpty ? fallback : s;
  }

  Widget _buildSelfTransferList(
    AppProvider p,
    Color textColor,
    Color subColor,
    Color goldColor,
  ) {
    final entries = p.selfBalanceTransfers;
    final fmt = NumberFormat('#,##,###.##');
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No self transfers yet.\nTap Transfer to move balance between Cash and Online.',
          textAlign: TextAlign.center,
          style: TextStyle(color: subColor, fontSize: 13, fontStyle: FontStyle.italic),
        ),
      );
    }
    final totalPages = (entries.length / _selfTransferPageSize).ceil();
    final safePage = totalPages == 0
        ? 0
        : (_selfTransferPage >= totalPages ? totalPages - 1 : _selfTransferPage);
    final start = safePage * _selfTransferPageSize;
    final end = (start + _selfTransferPageSize) > entries.length
        ? entries.length
        : (start + _selfTransferPageSize);
    final pageEntries = entries.sublist(start, end);

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            itemCount: pageEntries.length,
            itemBuilder: (ctx, i) {
              final e = pageEntries[i];
              final from = _asString(
                e,
                'from',
                fallback: _asString(e, 'transfer_from',
                    fallback: _asString(e, 'transferFrom', fallback: 'cash')),
              );
              final to = _asString(
                e,
                'to',
                fallback: _asString(e, 'transfer_to',
                    fallback: _asString(e, 'transferTo', fallback: 'online')),
              );
              final amount = _asDouble(e, 'amount') > 0
                  ? _asDouble(e, 'amount')
                  : (_asDouble(e, 'transfer_amount') > 0
                      ? _asDouble(e, 'transfer_amount')
                      : _asDouble(e, 'transferAmount'));
              final cashAfter = _asDouble(e, 'cashAfter') > 0
                  ? _asDouble(e, 'cashAfter')
                  : (_asDouble(e, 'cash_amount') > 0
                      ? _asDouble(e, 'cash_amount')
                      : _asDouble(e, 'cashAmount'));
              final onlineAfter = _asDouble(e, 'onlineAfter') > 0
                  ? _asDouble(e, 'onlineAfter')
                  : (_asDouble(e, 'online_amount') > 0
                      ? _asDouble(e, 'online_amount')
                      : _asDouble(e, 'onlineAmount'));
              final when = transferMapDate(Map<String, dynamic>.from(e));
              final whenText = when == null
                  ? 'Unknown time'
                  : DateFormat('dd MMM yyyy, hh:mm a').format(when);
              final note = _asString(
                e,
                'note',
                fallback: _asString(e, 'description'),
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppColors.gold400.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.gold400.withOpacity(0.3)),
                            ),
                            child: const Icon(Icons.swap_horiz_rounded, color: AppColors.gold500),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '₹${fmt.format(amount)}  ${from.toUpperCase()} -> ${to.toUpperCase()}',
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: Icon(Icons.more_vert_rounded, color: subColor),
                            onSelected: (v) async {
                              if (v != 'delete') return;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (dctx) => AlertDialog(
                                  title: const Text('Delete self transfer'),
                                  content: Text(
                                    'Delete ₹${fmt.format(amount)} ${from.toUpperCase()} -> ${to.toUpperCase()}?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(dctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    TextButton(
                                      onPressed: () => Navigator.pop(dctx, true),
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppColors.red,
                                      ),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true || !context.mounted) return;
                              final err = await p.deleteSelfBalanceTransfer(e);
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
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: const Text('Self transfer deleted'),
                                  backgroundColor: AppColors.green.withOpacity(0.9),
                                ),
                              );
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  'Delete',
                                  style: TextStyle(color: AppColors.red),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (cashAfter > 0 || onlineAfter > 0)
                        Text(
                          'Cash: ₹${fmt.format(cashAfter)}    Online: ₹${fmt.format(onlineAfter)}',
                          style: TextStyle(color: goldColor, fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      const SizedBox(height: 2),
                      Text(
                        whenText,
                        style: TextStyle(color: subColor, fontSize: 12),
                      ),
                      if (note.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Note: $note',
                          style: TextStyle(color: subColor, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Showing ${start + 1}-$end of ${entries.length}',
                  style: TextStyle(color: subColor, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                onPressed: safePage > 0
                    ? () => setState(() => _selfTransferPage = safePage - 1)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                '${safePage + 1}/$totalPages',
                style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
              ),
              IconButton(
                onPressed: safePage < (totalPages - 1)
                    ? () => setState(() => _selfTransferPage = safePage + 1)
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AddChitDialog extends StatefulWidget {
  final AppProvider provider;

  const _AddChitDialog({required this.provider});

  @override
  State<_AddChitDialog> createState() => _AddChitDialogState();
}

class _AddChitDialogState extends State<_AddChitDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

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
    final err = await widget.provider.addChitEntry(
      customerName: name,
      customerPhone: phone,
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
      title: const Text('Add Chit'),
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

class _AddOldBalanceDialog extends StatefulWidget {
  final AppProvider provider;

  const _AddOldBalanceDialog({required this.provider});

  @override
  State<_AddOldBalanceDialog> createState() => _AddOldBalanceDialogState();
}

class _AddOldBalanceDialogState extends State<_AddOldBalanceDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  late final TextEditingController _cashCtrl;
  late final TextEditingController _onlineCtrl;

  double get _totalAmount =>
      parseOldBalanceMoney(_cashCtrl.text) +
      parseOldBalanceMoney(_onlineCtrl.text);

  @override
  void initState() {
    super.initState();
    void bump() {
      if (mounted) setState(() {});
    }

    _cashCtrl = TextEditingController()..addListener(bump);
    _onlineCtrl = TextEditingController()..addListener(bump);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cashCtrl.dispose();
    _onlineCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final cash = parseOldBalanceMoney(_cashCtrl.text);
    final online = parseOldBalanceMoney(_onlineCtrl.text);
    final amt = _totalAmount;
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
    final err = await widget.provider.addOldBalanceEntry(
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
      title: const Text('Add Old Balance'),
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

class _SelfTransferDialog extends StatefulWidget {
  final AppProvider provider;
  const _SelfTransferDialog({required this.provider});

  @override
  State<_SelfTransferDialog> createState() => _SelfTransferDialogState();
}

class _SelfTransferDialogState extends State<_SelfTransferDialog> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _from = 'cash';
  String _to = 'online';
  bool _saving = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = parseOldBalanceMoney(_amountCtrl.text);
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter transfer amount'),
          backgroundColor: AppColors.red.withOpacity(0.9),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final err = await widget.provider.transferBetweenStoreBalances(
      from: _from,
      to: _to,
      amount: amount,
      note: _noteCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.red.withOpacity(0.92),
          duration: Duration(seconds: err.length > 80 ? 6 : 3),
        ),
      );
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Transfer completed and balance updated'),
        backgroundColor: AppColors.green.withOpacity(0.95),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cash = widget.provider.cashBalance;
    final online = widget.provider.onlineBalance;
    return AlertDialog(
      title: const Text('Self Transcation Transfer'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Cash: ₹${NumberFormat('#,##,###.##').format(cash)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              'Online: ₹${NumberFormat('#,##,###.##').format(online)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _from,
              decoration: const InputDecoration(labelText: 'Transfer from'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'online', child: Text('Online')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _from = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _to,
              decoration: const InputDecoration(labelText: 'Transfer to'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'online', child: Text('Online')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _to = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Transfer'),
        ),
      ],
    );
  }
}
