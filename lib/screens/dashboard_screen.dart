// lib/screens/dashboard_screen.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../utils/amount_format.dart';
import '../widgets/glass_card.dart';
import '../widgets/transaction_tile.dart';

class DashboardScreen extends StatelessWidget {
  final void Function(int) onNavigate;
  const DashboardScreen({super.key, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(builder: (context, p, _) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final now = DateTime.now();
      final recent = p.transactions.where((t) {
        final d = t.date;
        return d.year == now.year && d.month == now.month && d.day == now.day;
      }).take(5).toList();
      final catTotals = p.getCategoryTotals();
      final activeCats = ExpenseCategory.all
          .where((c) => (catTotals[c.id] ?? 0) > 0)
          .toList();

      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---- Greeting ----
            _buildGreeting(context, p, isDark),
            const SizedBox(height: 14),
            _SpotPricesHeader(p: p, isDark: isDark),
            const SizedBox(height: 20),

            // ---- Main balance card ----
            _GoldBalanceCard(balance: p.openingBalance, isDark: isDark),
            const SizedBox(height: 12),

            // ---- Cash / Online row ----
            Row(
              children: [
                Expanded(
                  child: _SmallBalanceCard(
                    label: 'Cash Balance',
                    amount: p.cashBalance,
                    emoji: '💵',
                    color: AppColors.green,
                    isDark: isDark,
                    onEdit: () => _showEditBalanceDialog(context, p, isCash: true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SmallBalanceCard(
                    label: 'Online Balance',
                    amount: p.onlineBalance,
                    emoji: '📲',
                    color: AppColors.gold500,
                    isDark: isDark,
                    onEdit: () => _showEditBalanceDialog(context, p, isCash: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ---- Quick actions ----
            _sectionLabel('Quick Actions', isDark),
            const SizedBox(height: 12),
            _buildQuickActions(context, isDark),
            const SizedBox(height: 24),

            // ---- Category breakdown ----
            if (activeCats.isNotEmpty) ...[
              _sectionLabel('Category Breakdown', isDark),
              const SizedBox(height: 12),
              _buildCategoryGrid(context, activeCats, catTotals, isDark),
              const SizedBox(height: 24),
            ],

            // ---- Recent transactions ----
            _sectionLabel('Recent Transactions', isDark),
            const SizedBox(height: 12),
            if (recent.isEmpty)
              _emptyState('No transactions yet.\nAdd a deposit to get started!', isDark)
            else
              Column(
                children: recent
                    .map((txn) => TransactionTile(
                          txn: txn,
                          onDelete: () => p.deleteTransaction(txn.id),
                        ))
                    .toList(),
              ),
          ],
        ),
      );
    });
  }

  Widget _buildGreeting(BuildContext context, AppProvider p, bool isDark) {
    final now = DateTime.now();
    final titleColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;
    final mutedColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_greeting()}, Akash 👋',
                  style: TextStyle(color: mutedColor, fontSize: 13)),
              const SizedBox(height: 2),
              Text(p.loggedInUser,
                  style: GoogleFonts.playfairDisplay(
                      color: titleColor,
                      fontSize: 22,
                      fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.gold400.withOpacity(isDark ? 0.1 : 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: isDark ? AppColors.borderGold : AppColors.lBorderGold),
          ),
          child: Text(
            DateFormat('dd MMM, EEE').format(now),
            style: TextStyle(
                color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActions(BuildContext context, bool isDark) {
    final actions = [
      {'emoji': '🛍️', 'label': 'Sales',    'tab': 1},
      {'emoji': '👥', 'label': 'Customers', 'tab': 2},
      {'emoji': '📤', 'label': 'Expense',   'tab': 3},
    ];
    final subColor = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    return Row(
      children: actions.map((a) {
        return Expanded(
          child: GestureDetector(
            onTap: () => onNavigate(a['tab'] as int),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Text(a['emoji'] as String,
                      style: const TextStyle(fontSize: 22)),
                  const SizedBox(height: 6),
                  Text(a['label'] as String,
                      style: TextStyle(
                          color: subColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        );
      }).expand((w) => [w, const SizedBox(width: 8)]).toList()
        ..removeLast(),
    );
  }

  Widget _buildCategoryGrid(
    BuildContext context,
    List<ExpenseCategory> cats,
    Map<String, double> totals,
    bool isDark,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale =
            MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.2);
        final isNarrow = width < 360;
        final crossAxisCount = isNarrow ? 2 : 3;
        final childAspectRatio = isNarrow ? 1.08 : (textScale > 1.08 ? 0.95 : 1.05);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: childAspectRatio,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: cats.length,
          itemBuilder: (_, i) {
            final cat = cats[i];
            final total = totals[cat.id] ?? 0;
            final catColor = Color(cat.colorValue);
            final subColor =
                isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
            return GlassCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(cat.emoji, style: const TextStyle(fontSize: 22)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cat.name,
                        style: TextStyle(
                            color: subColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '₹${formatRupeeFull(total)}',
                          style: TextStyle(
                              color: catColor,
                              fontSize: 14,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _emptyState(String msg, bool isDark) {
    final mutedColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    return GlassCard(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(msg,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: mutedColor, fontStyle: FontStyle.italic, fontSize: 13)),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, bool isDark) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: isDark ? AppColors.gold400 : AppColors.gold600,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.8,
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good Morning';
    if (h < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

}

// ---- Spot prices (Gold / Silver per gram) ----
class _SpotPricesHeader extends StatefulWidget {
  final AppProvider p;
  final bool isDark;
  const _SpotPricesHeader({required this.p, required this.isDark});

  @override
  State<_SpotPricesHeader> createState() => _SpotPricesHeaderState();
}

class _SpotPricesHeaderState extends State<_SpotPricesHeader> {
  late final TextEditingController _goldCtrl;
  late final TextEditingController _silverCtrl;
  bool _loadingRates = false;

  @override
  void initState() {
    super.initState();
    _goldCtrl = TextEditingController(
      text: widget.p.goldSpotPricePerGram > 0
          ? widget.p.goldSpotPricePerGram.toString()
          : '',
    );
    _silverCtrl = TextEditingController(
      text: widget.p.silverSpotPricePerGram > 0
          ? widget.p.silverSpotPricePerGram.toString()
          : '',
    );
  }

  @override
  void didUpdateWidget(covariant _SpotPricesHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.p.goldSpotPricePerGram != widget.p.goldSpotPricePerGram) {
      _goldCtrl.text = widget.p.goldSpotPricePerGram > 0
          ? widget.p.goldSpotPricePerGram.toString()
          : '';
    }
    if (oldWidget.p.silverSpotPricePerGram != widget.p.silverSpotPricePerGram) {
      _silverCtrl.text = widget.p.silverSpotPricePerGram > 0
          ? widget.p.silverSpotPricePerGram.toString()
          : '';
    }
  }

  Future<void> _pullFromServer() async {
    setState(() => _loadingRates = true);
    await widget.p.fetchCurrentMetalRatesFromApi();
    if (!mounted) return;
    setState(() {
      _loadingRates = false;
      _goldCtrl.text = widget.p.goldSpotPricePerGram > 0
          ? widget.p.goldSpotPricePerGram.toString()
          : '';
      _silverCtrl.text = widget.p.silverSpotPricePerGram > 0
          ? widget.p.silverSpotPricePerGram.toString()
          : '';
    });
  }

  @override
  void dispose() {
    _goldCtrl.dispose();
    _silverCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final border = isDark ? AppColors.borderGold : AppColors.lBorderGold;
    final label = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderColor: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TODAY\'S RATE (₹ per gram)',
                  style: TextStyle(
                    color: isDark ? AppColors.gold400 : AppColors.gold600,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              if (_loadingRates)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isDark ? AppColors.gold400 : AppColors.gold600,
                  ),
                )
              else
                IconButton(
                  tooltip: 'Refresh from server',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: Icon(
                    Icons.cloud_download_outlined,
                    size: 20,
                    color: isDark ? AppColors.gold400 : AppColors.gold600,
                  ),
                  onPressed: _pullFromServer,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Gold', style: TextStyle(color: label, fontSize: 11)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _goldCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixText: '₹ ',
                        hintText: '0',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Silver', style: TextStyle(color: label, fontSize: 11)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _silverCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixText: '₹ ',
                        hintText: '0',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                final g = double.tryParse(_goldCtrl.text.trim().replaceAll(',', '')) ?? 0;
                final s = double.tryParse(_silverCtrl.text.trim().replaceAll(',', '')) ?? 0;
                await widget.p.setSpotPrices(goldPerGram: g, silverPerGram: s);
                if (!context.mounted) return;
                if (g < 0.01 && s < 0.01) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text(
                          'Saved on device. Enter at least ₹0.01 per metal to sync to server.'),
                      backgroundColor: AppColors.green.withOpacity(0.95),
                      duration: const Duration(seconds: 3),
                    ),
                  );
                  return;
                }
                final apiErr = await widget.p.syncMetalRatesToServer(
                  goldPerGram: g,
                  silverPerGram: s,
                );
                if (!context.mounted) return;
                final ok = apiErr == null;
                final msg = ok
                    ? 'Rates saved on device and server'
                    : (apiErr.toLowerCase().contains('permission') ||
                            apiErr.toLowerCase().contains('403') ||
                            apiErr.toLowerCase().contains('admin')
                        ? 'Saved on device only. Server needs admin role to update DB: $apiErr'
                        : apiErr);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: ok
                        ? AppColors.green.withOpacity(0.95)
                        : AppColors.red.withOpacity(0.92),
                    duration: Duration(seconds: msg.length > 90 ? 6 : 3),
                  ),
                );
              },
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Update'),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Gold Balance Card ----
class _GoldBalanceCard extends StatelessWidget {
  final double balance;
  final bool isDark;
  const _GoldBalanceCard({required this.balance, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1A1408), const Color(0xFF2A2010), const Color(0xFF1A1408)]
              : [const Color(0xFFFFF8E1), const Color(0xFFFFF3C4), const Color(0xFFFFF8E1)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
            color: isDark ? AppColors.borderGold : AppColors.lBorderGold, width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold400.withOpacity(isDark ? 0.2 : 0.15),
            blurRadius: 32,
            spreadRadius: -6,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -20, top: -20,
            child: Container(
              width: 120, height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [AppColors.gold400.withOpacity(0.15), Colors.transparent],
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '⚖️  Opening Balance',
                style: TextStyle(
                    color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 10),
              ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [AppColors.gold200, AppColors.gold400, AppColors.gold600],
                ).createShader(bounds),
                child: Text(
                  '₹ ${formatRupeeFull(balance)}',
                  style: GoogleFonts.playfairDisplay(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      AppColors.gold400.withOpacity(0.5),
                      Colors.transparent
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Image.asset('assets/logo/logo.png', width: 18, height: 18, fit: BoxFit.contain),
                  const SizedBox(width: 8),
                  Text('Madha Jewellers Gold Wallet',
                      style: TextStyle(
                          color: isDark ? AppColors.textMuted : AppColors.lTextMuted,
                          fontSize: 11,
                          letterSpacing: 0.5)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Small Balance Card ----
class _SmallBalanceCard extends StatelessWidget {
  final String label, emoji;
  final double amount;
  final Color color;
  final bool isDark;
  final VoidCallback? onEdit;
  const _SmallBalanceCard({
    required this.label, required this.amount,
    required this.emoji, required this.color, required this.isDark,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final mutedColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    return GestureDetector(
      onTap: onEdit,
      behavior: HitTestBehavior.opaque,
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.3)),
              ),
              child: Center(child: Text(emoji, style: const TextStyle(fontSize: 18))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(label,
                            style: TextStyle(
                                color: mutedColor, fontSize: 11, fontWeight: FontWeight.w600)),
                      ),
                      if (onEdit != null)
                        Icon(Icons.edit_outlined, size: 14, color: mutedColor),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('₹${formatRupeeFull(amount)}',
                      style: TextStyle(
                          color: color, fontWeight: FontWeight.w700, fontSize: 15),
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

}

Future<void> _showEditBalanceDialog(
  BuildContext context,
  AppProvider p, {
  required bool isCash,
}) async {
  final current = isCash ? p.cashBalance : p.onlineBalance;
  final ctrl = TextEditingController(
    text: NumberFormat('#0.##').format(current),
  );
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final title = isCash ? 'Edit Cash Balance' : 'Edit Online Balance';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
      title: Text(title,
          style: TextStyle(
              color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary)),
      content: TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        autofocus: true,
        decoration: const InputDecoration(
          prefixText: '₹ ',
          hintText: 'Amount',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final raw = ctrl.text.trim().replaceAll(',', '').replaceAll('₹', '');
  final val = double.tryParse(raw);
  if (val == null || val < 0) return;
  final cashTarget = isCash ? val : p.cashBalance;
  final onlineTarget = isCash ? p.onlineBalance : val;
  final err = await p.syncStoreBalanceToApi(
    cashAmount: cashTarget,
    onlineAmount: onlineTarget,
  );
  if (!context.mounted) return;
  if (err != null) {
    if (err == 'Not signed in') {
      if (isCash) {
        await p.setCashBalanceTarget(val);
      } else {
        await p.setOnlineBalanceTarget(val);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Saved on device only (sign in to sync store balance).'),
          backgroundColor: AppColors.gold500.withOpacity(0.95),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    final adminHint = err.toLowerCase().contains('permission') ||
            err.toLowerCase().contains('403') ||
            err.toLowerCase().contains('admin')
        ? ' Admin or super_admin role required on the server.'
        : '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$err$adminHint'),
        backgroundColor: AppColors.red.withOpacity(0.92),
        duration: Duration(seconds: err.length > 80 ? 6 : 4),
      ),
    );
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: const Text('Cash / online balance saved on server'),
      backgroundColor: AppColors.green.withOpacity(0.95),
      duration: const Duration(seconds: 2),
    ),
  );
}
