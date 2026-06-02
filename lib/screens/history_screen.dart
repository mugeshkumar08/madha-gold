// lib/screens/history_screen.dart

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/transaction_tile.dart';
import '../utils/amount_format.dart';
import '../utils/api_date_parse.dart';

enum FilterPeriod { day, week, month, year, custom }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const int _historyPageSize = 10;

  FilterPeriod _period  = FilterPeriod.month;
  DateTime _customFrom  = DateTime.now().subtract(const Duration(days: 30));
  DateTime _customTo    = DateTime.now();
  String _catFilter     = 'all';
  String _typeFilter    = 'all'; // all | sales | expenses | remaining
  int _historyPage      = 0;
  final _searchCtrl = TextEditingController();

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            error ? AppColors.red.withOpacity(0.9) : AppColors.green.withOpacity(0.9),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  int _maxHistoryPageIndex(int totalItems) {
    if (totalItems <= 0) return 0;
    return (totalItems - 1) ~/ _historyPageSize;
  }

  int _clampedHistoryPage(int totalItems) {
    return _historyPage.clamp(0, _maxHistoryPageIndex(totalItems));
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {
          _historyPage = 0;
        }));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final p = context.read<AppProvider>();
      await p.syncLedgerFromApi();
      await p.fetchSelfBalanceTransferHistory();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTimeRange get _range {
    final now = DateTime.now();
    switch (_period) {
      case FilterPeriod.day:
        return DateTimeRange(
            start: DateTime(now.year, now.month, now.day), end: now);
      case FilterPeriod.week:
        final start = now.subtract(Duration(days: now.weekday - 1));
        return DateTimeRange(
            start: DateTime(start.year, start.month, start.day), end: now);
      case FilterPeriod.month:
        return DateTimeRange(
            start: DateTime(now.year, now.month, 1), end: now);
      case FilterPeriod.year:
        return DateTimeRange(start: DateTime(now.year, 1, 1), end: now);
      case FilterPeriod.custom:
        return DateTimeRange(start: _customFrom, end: _customTo);
    }
  }

  Future<void> _pickDate(bool isFrom) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final initial = isFrom ? _customFrom : _customTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: isDark
              ? const ColorScheme.dark(primary: AppColors.gold400, surface: Color(0xFF1A1628))
              : const ColorScheme.light(primary: AppColors.gold500, surface: Color(0xFFFFF8E1)),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        if (isFrom) {
          _customFrom = picked;
        } else {
          _customTo = picked;
        }
        _period = FilterPeriod.custom;
        _historyPage = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<AppProvider>(builder: (context, p, _) {
      final range    = _range;
      final catId    = _catFilter == 'all' ? null : _catFilter;
      final byCategory = p.getFiltered(from: range.start, to: range.end, categoryId: catId);
      var filtered = byCategory.where((t) {
        if (_typeFilter == 'sales') return t.isSale;
        if (_typeFilter == 'expenses') return t.isExpense;
        if (_typeFilter == 'remaining') {
          return t.showsInRemainingHistory;
        }
        return true;
      }).toList();
      // When signed in and the ledger includes API rows, hide offline-only txns so History matches the server.
      if (p.hasSessionToken) {
        final apiBacked = filtered
            .where((t) =>
                t.id.startsWith('api_sale:') || t.id.startsWith('api_exp:'))
            .toList();
        if (apiBacked.isNotEmpty) {
          filtered = apiBacked;
        }
      }

      final q = _searchCtrl.text.trim().toLowerCase();
      final listForDisplay = q.isEmpty
          ? filtered
          : filtered.where((t) {
              final desc = t.description.toLowerCase();
              final catName = t.isExpense
                  ? ExpenseCategory.byId(t.categoryId).name.toLowerCase()
                  : '';
              final amt = NumberFormat('#0.##').format(t.amount);
              return desc.contains(q) ||
                  catName.contains(q) ||
                  amt.contains(q) ||
                  t.amount.toString().contains(q);
            }).toList();

      final sales    = filtered.where((t) => t.isSale).fold(0.0, (s, t) => s + t.amount);
      final expenses = filtered.where((t) => t.isExpense).fold(0.0, (s, t) => s + t.amount);
      final net      = sales - expenses;
      final oldBalanceList = p.oldBalanceEntries.where((e) {
        final d = e.createdAt;
        final inDate = !d.isBefore(range.start) && !d.isAfter(range.end);
        if (!inDate) return false;
        if (q.isEmpty) return true;
        final name = e.customerName.toLowerCase();
        final phone = e.customerPhone.toLowerCase();
        final amount = e.totalAmount.toString();
        return name.contains(q) || phone.contains(q) || amount.contains(q);
      }).toList();
      final selfTransferList = p.selfBalanceTransfers.where((m) {
        final d = transferMapDate(Map<String, dynamic>.from(m));
        if (d == null) return false;
        final inDate = !d.isBefore(range.start) && !d.isAfter(range.end);
        if (!inDate) return false;
        if (q.isEmpty) return true;
        final from = (m['from'] ?? m['transfer_from'] ?? m['transferFrom'] ?? '').toString().toLowerCase();
        final to = (m['to'] ?? m['transfer_to'] ?? m['transferTo'] ?? '').toString().toLowerCase();
        final note = (m['note'] ?? m['description'] ?? '').toString().toLowerCase();
        final av = m['amount'] ?? m['transfer_amount'] ?? m['transferAmount'];
        final amount = '$av'.toLowerCase();
        return from.contains(q) || to.contains(q) || note.contains(q) || amount.contains(q);
      }).toList();

      final mutedColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
      final goldColor  = isDark ? AppColors.gold400 : AppColors.gold600;

      final totalCount = listForDisplay.length;
      final maxPageIdx = _maxHistoryPageIndex(totalCount);
      final pageIdx = _clampedHistoryPage(totalCount);
      if (pageIdx != _historyPage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _historyPage = pageIdx);
        });
      }
      final startIdx = pageIdx * _historyPageSize;
      final pageSlice = totalCount == 0
          ? const <AppTransaction>[]
          : listForDisplay.sublist(
              startIdx,
              math.min(startIdx + _historyPageSize, totalCount),
            );

      return RefreshIndicator(
        onRefresh: () async {
          await p.syncLedgerFromApi();
          await p.fetchOldBalances();
          await p.fetchSelfBalanceTransferHistory();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ---- Period Tabs ----
            _buildPeriodTabs(isDark),
            const SizedBox(height: 12),

            // ---- Custom Date Range ----
            if (_period == FilterPeriod.custom) ...[
              _buildCustomRange(isDark),
              const SizedBox(height: 12),
            ],

            // ---- Summary ----
            _buildSummary(sales, expenses, net, isDark),
            const SizedBox(height: 14),

            // ---- Type Filter ----
            _buildTypeFilter(isDark),
            const SizedBox(height: 10),

            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search description, category, amount…',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),

            // ---- Category Filter ----
            _buildCategoryFilter(isDark, p),
            const SizedBox(height: 10),

            // ---- Count ----
            Text(
              totalCount == 0
                  ? '0 transactions'
                  : 'Showing ${startIdx + 1}–${startIdx + pageSlice.length} of $totalCount',
              style: TextStyle(
                  color: mutedColor, fontSize: 12, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 12),

            // ---- Transaction List ----
            if (listForDisplay.isEmpty)
              GlassCard(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        const Text('📭', style: TextStyle(fontSize: 38)),
                        const SizedBox(height: 10),
                        Text(
                            q.isEmpty
                                ? 'No transactions in this period'
                                : 'No matches for your search',
                            style: TextStyle(
                                color: mutedColor,
                                fontStyle: FontStyle.italic,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              Column(
                children: pageSlice
                    .map((txn) => TransactionTile(
                          txn: txn,
                          onEdit: txn.isExpense
                              ? () => _showEditExpenseDialog(p, txn)
                              : null,
                          onDelete: () async {
                            final err = await p.deleteTransaction(txn.id);
                            if (!mounted) return;
                            if (err != null && err.trim().isNotEmpty) {
                              _snack(err, error: true);
                            } else {
                              _snack(
                                txn.isExpense
                                    ? 'Expense deleted'
                                    : 'Transaction deleted',
                              );
                            }
                          },
                        ))
                    .toList(),
              ),
              _buildHistoryPagination(
                mutedColor: mutedColor,
                goldColor: goldColor,
                pageIdx: pageIdx,
                maxPageIdx: maxPageIdx,
                totalCount: totalCount,
              ),
              const SizedBox(height: 16),
              _buildOldBalanceSection(oldBalanceList, mutedColor, goldColor, isDark),
              const SizedBox(height: 12),
              _buildSelfTransferSection(selfTransferList, mutedColor, goldColor, isDark),
            ],
          ],
        ),
        ),
      );
    });
  }

  Widget _buildPeriodTabs(bool isDark) {
    final tabs = [
      (FilterPeriod.day,    'Today'),
      (FilterPeriod.week,   'Week'),
      (FilterPeriod.month,  'Month'),
      (FilterPeriod.year,   'Year'),
      (FilterPeriod.custom, 'Custom'),
    ];
    return GlassCard(
      padding: const EdgeInsets.all(5),
      child: Row(
        children: tabs.map((t) {
          final active = _period == t.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() {
                _period = t.$1;
                _historyPage = 0;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.gold400.withOpacity(0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: active
                      ? Border.all(
                          color: isDark
                              ? AppColors.borderGold
                              : AppColors.lBorderGold)
                      : null,
                ),
                child: Text(
                  t.$2,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: active
                        ? (isDark ? AppColors.gold200 : AppColors.gold600)
                        : (isDark ? AppColors.textMuted : AppColors.lTextMuted),
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCustomRange(bool isDark) {
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;
    final subColor  = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(child: _dateChip(
              'FROM', _customFrom, () => _pickDate(true), isDark, textColor, subColor)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 0),
            child: Text('→',
                style: TextStyle(color: subColor, fontSize: 16)),
          ),
          Expanded(child: _dateChip(
              'TO', _customTo, () => _pickDate(false), isDark, textColor, subColor)),
        ],
      ),
    );
  }

  Widget _dateChip(String label, DateTime date, VoidCallback onTap,
      bool isDark, Color textColor, Color subColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                color: subColor, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1)),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0x12FFFFFF) : const Color(0xFFFFFBEE),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: isDark ? AppColors.borderGlass : AppColors.lBorderGlass),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_today_outlined,
                    color: isDark ? AppColors.gold400 : AppColors.gold500, size: 14),
                const SizedBox(width: 6),
                Text(DateFormat('dd MMM yy').format(date),
                    style: TextStyle(
                        color: textColor, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummary(double dep, double exp, double net, bool isDark) {
    final labelColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          _sumItem('Sales', dep, AppColors.green, labelColor),
          _divider(isDark),
          _sumItem('Expenses', exp, AppColors.red, labelColor),
          _divider(isDark),
          _sumItem('Net', net, net >= 0 ? AppColors.gold300 : AppColors.red, labelColor),
        ],
      ),
    );
  }

  Widget _sumItem(String label, double value, Color color, Color labelColor) => Expanded(
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    color: labelColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('₹${formatRupeeFull(value.abs())}',
                style: TextStyle(
                    color: color, fontWeight: FontWeight.w700, fontSize: 13)),
          ],
        ),
      );

  Widget _divider(bool isDark) => Container(
      width: 1,
      height: 32,
      color: isDark ? AppColors.borderGlass : AppColors.lBorderGlass);

  Widget _buildHistoryPagination({
    required Color mutedColor,
    required Color goldColor,
    required int pageIdx,
    required int maxPageIdx,
    required int totalCount,
  }) {
    if (totalCount <= _historyPageSize) {
      return const SizedBox.shrink();
    }
    final totalPages = maxPageIdx + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Previous page',
              onPressed: pageIdx > 0
                  ? () => setState(() => _historyPage = pageIdx - 1)
                  : null,
              icon: Icon(
                Icons.chevron_left_rounded,
                color: pageIdx > 0 ? goldColor : mutedColor,
              ),
            ),
            Expanded(
              child: Text(
                'Page ${pageIdx + 1} of $totalPages',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: mutedColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next page',
              onPressed: pageIdx < maxPageIdx
                  ? () => setState(() => _historyPage = pageIdx + 1)
                  : null,
              icon: Icon(
                Icons.chevron_right_rounded,
                color: pageIdx < maxPageIdx ? goldColor : mutedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryFilter(bool isDark, AppProvider p) {
    final allIds = ['all', ...p.allCategories.map((c) => c.id)];
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: allIds.map((id) {
          final active = _catFilter == id;
          final cat    = id == 'all' ? null : ExpenseCategory.byId(id);
          return GestureDetector(
            onTap: () => setState(() {
              _catFilter = id;
              _historyPage = 0;
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: active
                    ? AppColors.gold400.withOpacity(0.15)
                    : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
                borderRadius: BorderRadius.circular(50),
                border: Border.all(
                    color: active
                        ? AppColors.gold400
                        : (isDark ? AppColors.borderGlass : AppColors.lBorderGlass)),
              ),
              child: Text(
                id == 'all' ? '🔍 All' : '${cat!.emoji} ${cat.name}',
                style: TextStyle(
                    color: active
                        ? (isDark ? AppColors.gold200 : AppColors.gold600)
                        : (isDark ? AppColors.textSecondary : AppColors.lTextSecondary),
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTypeFilter(bool isDark) {
    final options = [
      ('all', 'All'),
      ('sales', 'Sales'),
      ('remaining', 'Remaining'),
      ('expenses', 'Expenses'),
    ];
    return SizedBox(
      height: 34,
      child: Row(
        children: options.map((o) {
          final active = _typeFilter == o.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() {
                _typeFilter = o.$1;
                _historyPage = 0;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: EdgeInsets.only(right: o.$1 == 'expenses' ? 0 : 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.gold400.withOpacity(0.15)
                      : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(
                    color: active
                        ? AppColors.gold400
                        : (isDark ? AppColors.borderGlass : AppColors.lBorderGlass),
                  ),
                ),
                child: Text(
                  o.$2,
                  style: TextStyle(
                    color: active
                        ? (isDark ? AppColors.gold200 : AppColors.gold600)
                        : (isDark ? AppColors.textSecondary : AppColors.lTextSecondary),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _showEditExpenseDialog(AppProvider p, AppTransaction txn) async {
    if (!txn.isExpense) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountCtrl = TextEditingController(text: txn.amount.toStringAsFixed(2));
    final descCtrl = TextEditingController(text: txn.description);
    var selectedDate = txn.date;
    var selectedPay = (txn.expensePayMethod ?? 'cash') == 'online' ? 'online' : 'cash';
    var selectedCategory = txn.categoryId;
    var isSaving = false;

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final categories = p.allCategories;
          final hasCategory = categories.any((c) => c.id == selectedCategory);
          if (!hasCategory && categories.isNotEmpty) {
            selectedCategory = categories.first.id;
          }
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Edit Expense',
                    style: TextStyle(
                      color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: hasCategory ? selectedCategory : null,
                    items: categories
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c.id,
                            child: Text('${c.emoji} ${c.name}'),
                          ),
                        )
                        .toList(),
                    onChanged: isSaving
                        ? null
                        : (v) {
                            if (v == null) return;
                            setDialogState(() => selectedCategory = v);
                          },
                    decoration: const InputDecoration(
                      labelText: 'Category',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountCtrl,
                    enabled: !isSaving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      prefixText: '₹ ',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    enabled: !isSaving,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Cash'),
                          selected: selectedPay == 'cash',
                          onSelected: isSaving
                              ? null
                              : (_) => setDialogState(() => selectedPay = 'cash'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Online'),
                          selected: selectedPay == 'online',
                          onSelected: isSaving
                              ? null
                              : (_) => setDialogState(() => selectedPay = 'online'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: isSaving
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: selectedDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now(),
                            );
                            if (picked == null) return;
                            setDialogState(() => selectedDate = picked);
                          },
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(DateFormat('dd MMM yyyy').format(selectedDate)),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSaving ? null : () => Navigator.pop(ctx, null),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final amount =
                                      double.tryParse(amountCtrl.text.trim()) ?? 0;
                                  final desc = descCtrl.text.trim();
                                  if (amount <= 0) {
                                    _snack('Please enter a valid amount', error: true);
                                    return;
                                  }
                                  if (desc.isEmpty) {
                                    _snack('Please enter expense description',
                                        error: true);
                                    return;
                                  }
                                  setDialogState(() => isSaving = true);
                                  final err = await p.updateExpenseTransaction(
                                    txnId: txn.id,
                                    amount: amount,
                                    description: desc,
                                    categoryId: selectedCategory,
                                    date: selectedDate,
                                    payMethod: selectedPay,
                                  );
                                  if (!ctx.mounted) return;
                                  if (err == null) {
                                    Navigator.pop(ctx, '__ok__');
                                  } else {
                                    setDialogState(() => isSaving = false);
                                    _snack(err, error: true);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold400.withOpacity(0.2),
                            foregroundColor:
                                isDark ? AppColors.gold300 : AppColors.gold600,
                            elevation: 0,
                          ),
                          child: Text(isSaving ? 'Saving...' : 'Save'),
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
    );
    if (result == '__ok__') {
      _snack('Expense updated');
      return;
    }
    if (result != null && result.trim().isNotEmpty) {
      _snack(result, error: true);
    }
  }

  Widget _buildOldBalanceSection(
    List<dynamic> rows,
    Color mutedColor,
    Color goldColor,
    bool isDark,
  ) {
    if (rows.isEmpty) {
      return GlassCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Old Balance: no records',
              style: TextStyle(color: mutedColor, fontSize: 12)),
        ),
      );
    }
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Old Balance History',
              style: TextStyle(color: goldColor, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 8),
          ...rows.take(10).map((e) {
            final due = (e.totalAmount - e.paidAmount) > 0 ? (e.totalAmount - e.paidAmount) : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${e.customerName} (${e.customerPhone})',
                      style: TextStyle(
                        color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text('Bal ₹${formatRupeeFull(due)}',
                      style: const TextStyle(color: AppColors.red, fontSize: 12)),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildSelfTransferSection(
    List<Map<String, dynamic>> rows,
    Color mutedColor,
    Color goldColor,
    bool isDark,
  ) {
    if (rows.isEmpty) {
      return GlassCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Self Transcation: no records',
              style: TextStyle(color: mutedColor, fontSize: 12)),
        ),
      );
    }
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Self Transcation History',
              style: TextStyle(color: goldColor, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 8),
          ...rows.take(10).map((m) {
            final from = (m['from'] ?? m['transfer_from'] ?? m['transferFrom'] ?? 'cash').toString();
            final to = (m['to'] ?? m['transfer_to'] ?? m['transferTo'] ?? 'online').toString();
            final rv = m['amount'] ?? m['transfer_amount'] ?? m['transferAmount'];
            final amount = rv is num ? rv.toDouble() : double.tryParse('$rv') ?? 0.0;
            final at = transferMapDate(Map<String, dynamic>.from(m));
            final when = at == null ? '--' : DateFormat('dd MMM, hh:mm a').format(at.toLocal());
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${from.toUpperCase()} -> ${to.toUpperCase()}',
                      style: TextStyle(
                        color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text('₹${formatRupeeFull(amount)}',
                      style: TextStyle(color: goldColor, fontWeight: FontWeight.w700, fontSize: 12)),
                  const SizedBox(width: 8),
                  Text(when, style: TextStyle(color: mutedColor, fontSize: 11)),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

}
