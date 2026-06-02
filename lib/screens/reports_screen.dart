// lib/screens/reports_screen.dart

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../utils/amount_format.dart';
import '../utils/api_date_parse.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

enum ReportPeriod { today, week, month, year, custom }

class _ReportsScreenState extends State<ReportsScreen>
    with SingleTickerProviderStateMixin {
  ReportPeriod _period = ReportPeriod.today;
  DateTimeRange? _customRange;
  late AnimationController _anim;
  late Animation<double> _fadeAnim;
  int _topTab = 0; // 0 = Reports, 1 = Rates
  String _rateMetalTab = 'both'; // both | gold | silver
  String _rateRangeTab = 'today'; // today | all | custom
  DateTimeRange? _rateCustomRange;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _fadeAnim = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _anim.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AppProvider>();
      p.syncLedgerFromApi();
      p.fetchChits();
      p.fetchOldBalances();
      p.fetchSelfBalanceTransferHistory();
    });
  }

  @override
  void dispose() { _anim.dispose(); super.dispose(); }

  DateTimeRange? get _range {
    final now = DateTime.now();
    switch (_period) {
      case ReportPeriod.today:
        return DateTimeRange(
          start: DateTime(now.year, now.month, now.day),
          end: now,
        );
      case ReportPeriod.week:
        return DateTimeRange(
          start: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)),
          end: now,
        );
      case ReportPeriod.month:
        return DateTimeRange(start: DateTime(now.year, now.month, 1), end: now);
      case ReportPeriod.year:
        return DateTimeRange(start: DateTime(now.year, 1, 1), end: now);
      case ReportPeriod.custom:
        return _customRange;
    }
  }

  List<Map<String, dynamic>> _filteredRateList({
    required List<Map<String, dynamic>> spotToday,
    required List<Map<String, dynamic>> spotAll,
  }) {
    switch (_rateRangeTab) {
      case 'today':
        return spotToday;
      case 'all':
        return spotAll;
      case 'custom':
        final r = _rateCustomRange;
        if (r == null) return [];
        return spotAll.where((e) {
          final at = DateTime.tryParse(e['at']?.toString() ?? '');
          if (at == null) return false;
          final d = DateTime(at.year, at.month, at.day);
          final start = DateTime(r.start.year, r.start.month, r.start.day);
          final end = DateTime(r.end.year, r.end.month, r.end.day);
          return !d.isBefore(start) && !d.isAfter(end);
        }).toList();
      default:
        return spotAll;
    }
  }

  /// True if [dt]'s calendar day is within [start]–[end] (inclusive).
  bool _calendarLocalInRange(DateTime dt, DateTime start, DateTime end) {
    final d = DateTime(dt.year, dt.month, dt.day);
    final s = DateTime(start.year, start.month, start.day);
    final e = DateTime(end.year, end.month, end.day);
    return !d.isBefore(s) && !d.isAfter(e);
  }

  /// Rate history rows: match **effective** date and/or **last update** time to the tab.
  /// Otherwise a rate edited today but with an older effective date vanishes from "Today".
  bool _metalApiRowMatchesDateTab(Map<String, dynamic> row) {
    if (_rateRangeTab == 'all') return true;
    final eff = row['effectiveAt'] as DateTime?;
    final disp = row['displayAt'] as DateTime?;
    final now = DateTime.now();
    if (_rateRangeTab == 'today') {
      bool isToday(DateTime? x) =>
          x != null &&
          x.year == now.year &&
          x.month == now.month &&
          x.day == now.day;
      return isToday(eff) || isToday(disp);
    }
    if (_rateRangeTab == 'custom') {
      final range = _rateCustomRange;
      if (range == null) return false;
      bool inRange(DateTime? x) =>
          x != null && _calendarLocalInRange(x, range.start, range.end);
      return inRange(eff) || inRange(disp);
    }
    return true;
  }

  List<Map<String, dynamic>> _filteredMetalApiRows(
      List<Map<String, dynamic>> rows) {
    Iterable<Map<String, dynamic>> r = rows.where((row) {
      final mt = (row['metalType'] ?? '').toString();
      if (_rateMetalTab == 'gold') return mt == 'gold';
      if (_rateMetalTab == 'silver') return mt == 'silver';
      return true;
    });
    if (_rateRangeTab != 'all') {
      r = r.where(_metalApiRowMatchesDateTab);
    }
    DateTime? sortKey(Map<String, dynamic> m) =>
        (m['displayAt'] ?? m['effectiveAt']) as DateTime?;
    final list = r.toList();
    list.sort((a, b) {
      final ta = sortKey(a);
      final tb = sortKey(b);
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });
    return list;
  }

  Future<void> _onRateRangeTap(String id) async {
    if (id == 'custom') {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: now,
        initialDateRange: _rateCustomRange ??
            DateTimeRange(
              start: now.subtract(const Duration(days: 7)),
              end: now,
            ),
      );
      if (!mounted || picked == null) return;
      setState(() {
        _rateCustomRange = picked;
        _rateRangeTab = 'custom';
      });
    } else {
      setState(() => _rateRangeTab = id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final mutedColor = isDark ? AppColors.textMuted     : AppColors.lTextMuted;
    final secColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final goldColor  = isDark ? AppColors.gold400 : AppColors.gold600;
    final borderGold = isDark ? AppColors.borderGold : AppColors.lBorderGold;

    return Consumer<AppProvider>(builder: (context, p, _) {
      final range    = _range;
      final catTotals = p.getCategoryTotals(from: range?.start, to: range?.end);
      final allTxns  = range == null
          ? p.transactions
          : p.getFiltered(from: range.start, to: range.end);
      final dep     = allTxns.where((t) => t.isSale).fold(0.0, (s, t) => s + t.amount);
      final exp     = allTxns.where((t) => t.isExpense).fold(0.0, (s, t) => s + t.amount);
      final monthly = p.getMonthlyTrend();
      final today = DateTime.now();
      final spotToday = p.spotRateHistory.where((e) {
        final atStr = e['at']?.toString();
        final at = atStr != null ? DateTime.tryParse(atStr) : null;
        if (at == null) return false;
        return at.year == today.year && at.month == today.month && at.day == today.day;
      }).toList();
      final spotAll = p.spotRateHistory.toList();
      final chit = p.chitEntries;
      final chitTotal = chit.fold(0.0, (s, c) => s + c.paidAmount);
      final oldBalances = p.oldBalanceEntries.where((e) {
        if (range == null) return true;
        final d = e.createdAt;
        return !d.isBefore(range.start) && !d.isAfter(range.end);
      }).toList();
      final oldBalTotal = oldBalances.fold(0.0, (s, e) => s + e.totalAmount);
      final oldBalPaid = oldBalances.fold(0.0, (s, e) => s + e.paidAmount);
      final oldBalPending = (oldBalTotal - oldBalPaid) > 0 ? (oldBalTotal - oldBalPaid) : 0.0;
      final transferRows = p.selfBalanceTransfers.where((m) {
        if (range == null) return true;
        final d = transferMapDate(Map<String, dynamic>.from(m));
        if (d == null) return false;
        return !d.isBefore(range.start) && !d.isAfter(range.end);
      }).toList();
      double transferTotal = 0.0;
      for (final m in transferRows) {
        final v = m['amount'] ?? m['transfer_amount'] ?? m['transferAmount'];
        if (v is num) {
          transferTotal += v.toDouble();
        } else {
          transferTotal += double.tryParse('${v ?? ''}') ?? 0.0;
        }
      }

      return RefreshIndicator(
        onRefresh: () async {
          await p.syncLedgerFromApi();
          await p.fetchChits();
          await p.fetchOldBalances();
          await p.fetchSelfBalanceTransferHistory();
          if (_topTab == 1) await p.fetchMetalRatesFromApi();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
          child: FadeTransition(
            opacity: _fadeAnim,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top tabs: Reports / Rates
              GlassCard(
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    _topPill(0, 'Reports', isDark, borderGold),
                    const SizedBox(width: 6),
                    _topPill(
                      1,
                      'Rates',
                      isDark,
                      borderGold,
                      onAfterSelect: () {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted) return;
                          context.read<AppProvider>().fetchMetalRatesFromApi();
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_topTab == 1) ...[
                _buildRatesTab(
                  context: context,
                  p: p,
                  spotToday: spotToday,
                  spotAll: spotAll,
                  isDark: isDark,
                  mutedColor: mutedColor,
                  secColor: secColor,
                  textColor: textColor,
                  goldColor: goldColor,
                  borderGold: borderGold,
                ),
              ] else ...[
              // Period tabs
              GlassCard(
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    _tab(ReportPeriod.today, 'Today', isDark, borderGold),
                    _tab(ReportPeriod.week,  'Weekly', isDark, borderGold),
                    _tab(ReportPeriod.month, 'Monthly', isDark, borderGold),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              GlassCard(
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    _tab(ReportPeriod.year,   'Yearly', isDark, borderGold),
                    _tab(ReportPeriod.custom, 'Custom Date', isDark, borderGold),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Summary cards
              _buildSummaryCards(dep, exp, isDark, mutedColor),
              const SizedBox(height: 24),

              // Category breakdown
              _sectionLabel('Expense by Category', goldColor),
              const SizedBox(height: 12),
              catTotals.isEmpty
                  ? _empty('No expenses recorded yet', mutedColor)
                  : _buildCategorySection(catTotals, isDark, textColor, secColor),
              const SizedBox(height: 24),

              // 6-Month Trend
              _sectionLabel('6-Month Trend', goldColor),
              const SizedBox(height: 12),
              _buildTrendChart(monthly, isDark, mutedColor),
              const SizedBox(height: 24),

              // Chit report
              _sectionLabel('Chit Report', goldColor),
              const SizedBox(height: 12),
              _buildChitReport(
                chitTotal: chitTotal,
                isDark: isDark,
                mutedColor: mutedColor,
                textColor: textColor,
                secColor: secColor,
                entries: chit,
              ),
              const SizedBox(height: 24),

              _sectionLabel('Old Balance Report', goldColor),
              const SizedBox(height: 12),
              _buildOldBalanceReport(
                total: oldBalTotal,
                paid: oldBalPaid,
                pending: oldBalPending,
                entries: oldBalances,
                mutedColor: mutedColor,
                textColor: textColor,
                secColor: secColor,
              ),
              const SizedBox(height: 24),

              _sectionLabel('Self Transcation Report', goldColor),
              const SizedBox(height: 12),
              _buildSelfTransferReport(
                totalTransfer: transferTotal,
                rows: transferRows,
                mutedColor: mutedColor,
                textColor: textColor,
                secColor: secColor,
              ),
              ],
            ],
            ),
          ),
        ),
      );
    });
  }

  Widget _topPill(
    int idx,
    String label,
    bool isDark,
    Color borderGold, {
    VoidCallback? onAfterSelect,
  }) {
    final active = _topTab == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _topTab = idx);
          onAfterSelect?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? AppColors.gold400.withOpacity(0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active ? Border.all(color: borderGold) : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active
                  ? (isDark ? AppColors.gold200 : AppColors.gold600)
                  : (isDark ? AppColors.textMuted : AppColors.lTextMuted),
              fontSize: 12,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRatesTab({
    required BuildContext context,
    required AppProvider p,
    required List<Map<String, dynamic>> spotToday,
    required List<Map<String, dynamic>> spotAll,
    required bool isDark,
    required Color mutedColor,
    required Color secColor,
    required Color textColor,
    required Color goldColor,
    required Color borderGold,
  }) {
    final useServerRows = p.metalRatesApiRows.isNotEmpty;
    final list = useServerRows
        ? _filteredMetalApiRows(p.metalRatesApiRows)
        : _filteredRateList(spotToday: spotToday, spotAll: spotAll);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(5),
          child: Row(
            children: [
              _ratePill('today', 'Today', isDark, borderGold, isRange: true),
              const SizedBox(width: 6),
              _ratePill('all', 'All', isDark, borderGold, isRange: true),
              const SizedBox(width: 6),
              _ratePill('custom', 'Custom', isDark, borderGold, isRange: true),
            ],
          ),
        ),
        if (_rateRangeTab == 'custom' && _rateCustomRange != null) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 8),
            child: Text(
              '${DateFormat('dd MMM yyyy').format(_rateCustomRange!.start)} – ${DateFormat('dd MMM yyyy').format(_rateCustomRange!.end)}',
              style: TextStyle(
                color: mutedColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.all(5),
          child: Row(
            children: [
              _ratePill('both', 'Both', isDark, borderGold),
              const SizedBox(width: 6),
              _ratePill('gold', 'Gold', isDark, borderGold),
              const SizedBox(width: 6),
              _ratePill('silver', 'Silver', isDark, borderGold),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _sectionLabel('Gold & Silver Rate Update History', goldColor),
        const SizedBox(height: 12),
        list.isEmpty
            ? _empty('No rate updates found', mutedColor)
            : GlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (useServerRows)
                      for (var i = 0; i < list.length; i++) ...[
                        _metalApiRateRow(
                          context: context,
                          p: p,
                          row: list[i],
                          mutedColor: mutedColor,
                          secColor: secColor,
                          textColor: textColor,
                          goldColor: goldColor,
                        ),
                        if (i != list.length - 1)
                          Divider(
                              height: 14,
                              color: isDark
                                  ? AppColors.borderGlass
                                  : AppColors.lBorderGlass),
                      ]
                    else
                      for (var i = list.length - 1; i >= 0; i--) ...[
                        _rateRow(
                          current: list[i],
                          previous: (i > 0) ? list[i - 1] : null,
                          mutedColor: mutedColor,
                          secColor: secColor,
                          textColor: textColor,
                        ),
                        if (i != 0)
                          Divider(
                              height: 14,
                              color: isDark
                                  ? AppColors.borderGlass
                                  : AppColors.lBorderGlass),
                      ],
                  ],
                ),
              ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _ratePill(String id, String label, bool isDark, Color borderGold, {bool isRange = false}) {
    final active = isRange ? (_rateRangeTab == id) : (_rateMetalTab == id);
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          if (isRange) {
            await _onRateRangeTap(id);
          } else {
            setState(() => _rateMetalTab = id);
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.gold400.withOpacity(0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active ? Border.all(color: borderGold) : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active
                  ? (isDark ? AppColors.gold200 : AppColors.gold600)
                  : (isDark ? AppColors.textMuted : AppColors.lTextMuted),
              fontSize: 11,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _rateRow({
    required Map<String, dynamic> current,
    required Map<String, dynamic>? previous,
    required Color mutedColor,
    required Color secColor,
    required Color textColor,
  }) {
    final at = DateTime.tryParse(current['at']?.toString() ?? '');
    final g = (current['gold'] as num?)?.toDouble() ?? 0;
    final s = (current['silver'] as num?)?.toDouble() ?? 0;
    final pg = previous == null ? null : (previous['gold'] as num?)?.toDouble();
    final ps = previous == null ? null : (previous['silver'] as num?)?.toDouble();

    String deltaText(double? prev, double cur) {
      if (prev == null) return '';
      final d = cur - prev;
      if (d.abs() < 0.0001) return ' (0)';
      final sign = d > 0 ? '+' : '';
      return ' ($sign${NumberFormat('#,##,###.##').format(d)})';
    }

    final time = at == null ? '--' : DateFormat('dd MMM · hh:mm a').format(at);

    final showGold = _rateMetalTab == 'both' || _rateMetalTab == 'gold';
    final showSilver = _rateMetalTab == 'both' || _rateMetalTab == 'silver';

    return Row(
      children: [
        SizedBox(
          width: 120,
          child: Text(
            time,
            style: TextStyle(color: mutedColor, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showGold)
                Text(
                  'Gold ₹${NumberFormat('#,##,###.##').format(g)}${deltaText(pg, g)}',
                  style: TextStyle(color: textColor, fontSize: 12, fontWeight: FontWeight.w800),
                  textAlign: TextAlign.end,
                ),
              if (showSilver)
                Text(
                  'Silver ₹${NumberFormat('#,##,###.##').format(s)}${deltaText(ps, s)}',
                  style: TextStyle(color: secColor, fontSize: 12, fontWeight: FontWeight.w800),
                  textAlign: TextAlign.end,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _metalApiRateRow({
    required BuildContext context,
    required AppProvider p,
    required Map<String, dynamic> row,
    required Color mutedColor,
    required Color secColor,
    required Color textColor,
    required Color goldColor,
  }) {
    final displayAt = row['displayAt'] as DateTime?;
    final effectiveAt = row['effectiveAt'] as DateTime?;
    final metal = (row['metalType'] ?? '').toString();
    final rate = (row['ratePerGram'] as num?)?.toDouble() ?? 0.0;
    final String time;
    if (displayAt != null) {
      time = DateFormat('dd MMM yyyy · hh:mm a').format(displayAt.toLocal());
    } else if (effectiveAt != null) {
      time = DateFormat('dd MMM yyyy').format(effectiveAt.toLocal());
    } else {
      time = '--';
    }
    final label = metal == 'gold' ? 'Gold' : 'Silver';
    final rateColor = metal == 'gold' ? textColor : secColor;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                time,
                style: TextStyle(
                  color: mutedColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$label · ₹${NumberFormat('#,##,###.##').format(rate)} / g',
                style: TextStyle(
                  color: rateColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          icon: Icon(Icons.edit_outlined, size: 20, color: goldColor),
          onPressed: () => _editMetalRateRow(context, p, row),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        ),
        IconButton(
          icon: Icon(Icons.delete_outline,
              size: 20, color: AppColors.red.withOpacity(0.85)),
          onPressed: () => _confirmDeleteMetalRate(context, p, row),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        ),
      ],
    );
  }

  Future<void> _editMetalRateRow(
    BuildContext context,
    AppProvider p,
    Map<String, dynamic> row,
  ) async {
    final id = row['id'] as int;
    final metal = row['metalType'] as String;
    final rate = (row['ratePerGram'] as num).toDouble();
    final serverYmd = row['effectiveDateYmd'] as String?;
    final at = row['effectiveAt'] as DateTime?;
    final rateCtrl =
        TextEditingController(text: rate.toStringAsFixed(2));
    // Anchor picker to server DATE (yyyy-MM-dd) to avoid UTC/local shifting the day.
    var pickedDate = DateTime.now();
    if (serverYmd != null && serverYmd.length == 10) {
      final parts = serverYmd.split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) {
          pickedDate = DateTime(y, m, d);
        }
      }
    } else {
      pickedDate = at ?? DateTime.now();
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor:
              isDark ? const Color(0xFF141420) : Colors.white,
          title: Text(
            'Edit ${metal == 'gold' ? 'Gold' : 'Silver'} rate',
            style: TextStyle(
              color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: rateCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(
                  color:
                      isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: '₹ per gram',
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: pickedDate,
                      firstDate: DateTime(2020),
                      lastDate:
                          DateTime.now().add(const Duration(days: 365)),
                    );
                    if (d != null) setSt(() => pickedDate = d);
                  },
                  child: Text(
                    'Effective: ${DateFormat('dd MMM yyyy').format(pickedDate)}',
                    style: TextStyle(color: goldColorForDialog(isDark)),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final newRate =
        double.tryParse(rateCtrl.text.trim().replaceAll(',', ''));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      rateCtrl.dispose();
    });

    if (ok != true || !context.mounted) return;
    if (newRate == null || newRate < 0) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Enter a valid rate'),
          backgroundColor: AppColors.red.withOpacity(0.9),
        ),
      );
      return;
    }

    final pickedYmd =
        '${pickedDate.year.toString().padLeft(4, '0')}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
    // Same calendar day as server: omit effective date on PUT (rate-only). Sending the
    // date again often triggers “already exists” validators that behave like INSERT.
    // New day chosen: send yyyy-MM-dd so the server can move the row.
    final String? effectiveToSend =
        (serverYmd != null && pickedYmd == serverYmd) ? null : pickedYmd;
    final err = await p.updateMetalRateById(
      id: id,
      metalType: metal,
      ratePerGram: newRate,
      effectiveDateIso: effectiveToSend,
    );
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.red.withOpacity(0.9),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Rate updated'),
          backgroundColor: AppColors.green.withOpacity(0.95),
        ),
      );
      setState(() {});
    }
  }

  Color goldColorForDialog(bool isDark) =>
      isDark ? AppColors.gold400 : AppColors.gold600;

  Future<void> _confirmDeleteMetalRate(
    BuildContext context,
    AppProvider p,
    Map<String, dynamic> row,
  ) async {
    final id = row['id'] as int;
    final metal = row['metalType'] as String;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        title: Text(
          'Delete rate?',
          style: TextStyle(
            color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Remove this ${metal == 'gold' ? 'gold' : 'silver'} rate from the server?',
          style: TextStyle(
            color:
                isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
          ),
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
    final err = await p.deleteMetalRateById(id);
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.red.withOpacity(0.9),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Rate deleted'),
          backgroundColor: AppColors.green.withOpacity(0.95),
        ),
      );
      setState(() {});
    }
  }

  Widget _tab(ReportPeriod p, String label, bool isDark, Color borderGold) {
    final active = _period == p;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          if (p == ReportPeriod.custom) {
            final now = DateTime.now();
            final picked = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2020),
              lastDate: now,
              initialDateRange: _customRange ??
                  DateTimeRange(
                    start: now.subtract(const Duration(days: 7)),
                    end: now,
                  ),
            );
            if (picked == null) return;
            setState(() {
              _customRange = picked;
              _period = p;
            });
          } else {
            setState(() => _period = p);
          }
          _anim.forward(from: 0);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.gold400.withOpacity(0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active ? Border.all(color: borderGold) : null,
          ),
          child: Text(label,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: active
                      ? (isDark ? AppColors.gold200 : AppColors.gold600)
                      : (isDark ? AppColors.textMuted : AppColors.lTextMuted),
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
        ),
      ),
    );
  }

  Widget _buildSummaryCards(double dep, double exp, bool isDark, Color mutedColor) {
    final net  = dep - exp;
    final rate = dep == 0 ? 0.0 : (exp / dep * 100);
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.7,
      children: [
        _reportCard('🛍️', 'Total Sales',    dep, AppColors.green, mutedColor),
        _reportCard('📤', 'Total Spent',   exp, AppColors.red,   mutedColor),
        _reportCard('⚖️', 'Net Balance',   net, net >= 0 ? AppColors.gold300 : AppColors.red, mutedColor),
        _rateCard(rate, isDark, mutedColor),
      ],
    );
  }

  Widget _reportCard(String icon, String label, double value, Color color, Color mutedColor) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(icon, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      color: mutedColor, fontSize: 11, fontWeight: FontWeight.w600)),
            ],
          ),
          Text(
            '₹${formatRupeeFull(value.abs())}',
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ],
      ),
    );
  }

  Widget _rateCard(double rate, bool isDark, Color mutedColor) {
    final progressBg = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Text('📊', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Text('Spend Rate',
                  style: TextStyle(
                      color: mutedColor, fontSize: 11, fontWeight: FontWeight.w600)),
            ],
          ),
          Row(
            children: [
              Text(
                '${rate.toStringAsFixed(1)}%',
                style: TextStyle(
                    color: rate > 80 ? AppColors.red : AppColors.gold400,
                    fontWeight: FontWeight.w700,
                    fontSize: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (rate / 100).clamp(0, 1),
                    backgroundColor: progressBg,
                    color: rate > 80 ? AppColors.red : AppColors.gold400,
                    minHeight: 6,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategorySection(
      Map<String, double> totals, bool isDark, Color textColor, Color secColor) {
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = sorted.fold(0.0, (s, e) => s + e.value);

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          SizedBox(
            height: 200,
            child: PieChart(
              PieChartData(
                sections: sorted.map((e) {
                  final cat = ExpenseCategory.byId(e.key);
                  final pct = total > 0 ? e.value / total : 0.0;
                  return PieChartSectionData(
                    value: e.value,
                    color: Color(cat.colorValue).withOpacity(0.85),
                    title: pct > 0.07 ? '${(pct * 100).toInt()}%' : '',
                    titleStyle: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                    radius: 75,
                  );
                }).toList(),
                centerSpaceRadius: 44,
                sectionsSpace: 2,
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Legend
          ...sorted.map((e) {
            final cat = ExpenseCategory.byId(e.key);
            final pct = total > 0 ? e.value / total * 100 : 0.0;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Container(
                    width: 12, height: 12,
                    decoration: BoxDecoration(
                      color: Color(cat.colorValue),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(cat.emoji, style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(cat.name,
                        style: TextStyle(color: secColor, fontSize: 13)),
                  ),
                  Text('${pct.toStringAsFixed(1)}%',
                      style: TextStyle(
                          color: Color(cat.colorValue),
                          fontWeight: FontWeight.w600,
                          fontSize: 12)),
                  const SizedBox(width: 8),
                  Text('₹${formatRupeeFull(e.value)}',
                      style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 13)),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTrendChart(
      List<Map<String, dynamic>> monthly, bool isDark, Color mutedColor) {
    final maxVal = monthly
        .map((m) => [(m['deposits'] as double), (m['expenses'] as double)])
        .expand((e) => e)
        .fold(0.0, (max, v) => v > max ? v : max);

    final gridLineColor = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Legend
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _legendDot(AppColors.green, 'Deposits', mutedColor),
              const SizedBox(width: 20),
              _legendDot(AppColors.red, 'Expenses', mutedColor),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 180,
            child: BarChart(
              BarChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: maxVal > 0 ? maxVal / 4 : 1,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: gridLineColor,
                    strokeWidth: 1,
                    dashArray: [4, 4],
                  ),
                ),
                titlesData: FlTitlesData(
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, _) {
                        final m = monthly[v.toInt()]['month'] as DateTime;
                        return Text(
                          DateFormat('MMM').format(m),
                          style: TextStyle(color: mutedColor, fontSize: 10),
                        );
                      },
                      reservedSize: 22,
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      getTitlesWidget: (v, _) => Text(
                        formatRupeeFull(v),
                        style: TextStyle(color: mutedColor, fontSize: 9),
                      ),
                    ),
                  ),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles:   const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(show: false),
                barGroups: List.generate(monthly.length, (i) {
                  final dep = monthly[i]['deposits'] as double;
                  final exp = monthly[i]['expenses'] as double;
                  return BarChartGroupData(
                    x: i,
                    barsSpace: 4,
                    barRods: [
                      BarChartRodData(
                        toY: dep,
                        color: AppColors.green,
                        width: 10,
                        borderRadius:
                            const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                      BarChartRodData(
                        toY: exp,
                        color: AppColors.red,
                        width: 10,
                        borderRadius:
                            const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                    ],
                  );
                }),
                maxY: maxVal > 0 ? maxVal * 1.2 : 10,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label, Color textColor) => Row(
    children: [
      Container(
          width: 10, height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(label, style: TextStyle(color: textColor, fontSize: 12)),
    ],
  );

  Widget _buildChitReport({
    required double chitTotal,
    required bool isDark,
    required Color mutedColor,
    required Color textColor,
    required Color secColor,
    required List<dynamic> entries,
  }) {
    if (entries.isEmpty) {
      return _empty('No chit records yet', mutedColor);
    }
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _reportCard('🧾', 'Chit Collected', chitTotal, AppColors.gold400, mutedColor),
          const SizedBox(height: 12),
          ...entries.map((e) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.customerName,
                            style: TextStyle(color: textColor, fontWeight: FontWeight.w700)),
                        if ((e.customerPhone as String).isNotEmpty)
                          Text('📞 ${e.customerPhone}', style: TextStyle(color: secColor, fontSize: 12)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('₹${formatRupeeFull(e.paidAmount)}',
                          style: TextStyle(
                            color: AppColors.gold400,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          )),
                    ],
                  ),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildOldBalanceReport({
    required double total,
    required double paid,
    required double pending,
    required List<dynamic> entries,
    required Color mutedColor,
    required Color textColor,
    required Color secColor,
  }) {
    if (entries.isEmpty) return _empty('No old balance records in selected period', mutedColor);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _reportCard('🧾', 'Old Bal Total', total, AppColors.gold400, mutedColor),
          const SizedBox(height: 12),
          ...entries.take(10).map((e) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.customerName, style: TextStyle(color: textColor, fontWeight: FontWeight.w700)),
                        if ((e.customerPhone as String).isNotEmpty)
                          Text('📞 ${e.customerPhone}', style: TextStyle(color: secColor, fontSize: 12)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('₹${formatRupeeFull(e.totalAmount)}',
                          style: TextStyle(
                            color: AppColors.gold400,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          )),
                    ],
                  ),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildSelfTransferReport({
    required double totalTransfer,
    required List<Map<String, dynamic>> rows,
    required Color mutedColor,
    required Color textColor,
    required Color secColor,
  }) {
    if (rows.isEmpty) return _empty('No self transfer records in selected period', mutedColor);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _reportCard('🔁', 'Total Transfer', totalTransfer, AppColors.gold400, mutedColor),
          const SizedBox(height: 12),
          ...rows.take(10).map((m) {
            final from = (m['from'] ?? m['transfer_from'] ?? m['transferFrom'] ?? 'cash').toString();
            final to = (m['to'] ?? m['transfer_to'] ?? m['transferTo'] ?? 'online').toString();
            final rv = m['amount'] ?? m['transfer_amount'] ?? m['transferAmount'];
            final amount = rv is num ? rv.toDouble() : double.tryParse('$rv') ?? 0;
            final at = transferMapDate(Map<String, dynamic>.from(m));
            final atText = at == null ? '--' : DateFormat('dd MMM yyyy, hh:mm a').format(at.toLocal());
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${from.toUpperCase()} -> ${to.toUpperCase()}',
                      style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '₹${formatRupeeFull(amount)}',
                    style: TextStyle(color: AppColors.gold400, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    atText,
                    style: TextStyle(color: secColor, fontSize: 11),
                  ),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _empty(String msg, Color mutedColor) => GlassCard(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(msg,
            style: TextStyle(color: mutedColor, fontStyle: FontStyle.italic)),
      ),
    ),
  );

  Widget _sectionLabel(String text, Color color) => Text(
    text.toUpperCase(),
    style: TextStyle(
        color: color, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.8),
  );
}
