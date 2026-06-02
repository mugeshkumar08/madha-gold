// lib/screens/sales_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../utils/amount_format.dart';
import '../models/api_product_type.dart';
import '../widgets/glass_card.dart';
import '../widgets/gold_button.dart';
import '../widgets/product_type_form_dialog.dart';
import 'product_types_screen.dart';

class _SaleLineFieldControllers {
  _SaleLineFieldControllers({required this.onChanged, required String initialMetal}) {
    metalType = initialMetal;
    weight.addListener(onChanged);
    amount.addListener(onChanged);
  }

  final TextEditingController weight = TextEditingController();
  final TextEditingController amount = TextEditingController();
  final VoidCallback onChanged;
  late String metalType; // gold | silver

  void dispose() {
    weight.dispose();
    amount.dispose();
  }
}

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});
  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _customerNameCtrl    = TextEditingController();
  final _customerPhoneCtrl   = TextEditingController();
  final _cashAmountCtrl      = TextEditingController();
  final _onlineAmountCtrl    = TextEditingController();
  final _remainingAmountCtrl = TextEditingController();
  final _billCtrl            = TextEditingController();
  final _noteCtrl            = TextEditingController();
  final _oldGoldWeightCtrl   = TextEditingController();
  final _oldGoldAmountCtrl   = TextEditingController();
  final _oldSilverWeightCtrl = TextEditingController();
  final _oldSilverAmountCtrl = TextEditingController();
  DateTime _date             = DateTime.now();
  String _selectedMetal      = 'gold';
  final Set<String> _selectedProducts = {};
  final Map<String, _SaleLineFieldControllers> _lineFields = {};
  bool _loading = false;
  String? _productChipsSig;
  final ScrollController _pageScrollCtrl = ScrollController();
  String? _editingTxnId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppProvider>().fetchProductTypes();
    });
    _syncLineFields();
    _oldGoldAmountCtrl.addListener(_onAmountChanged);
    _oldSilverAmountCtrl.addListener(_onAmountChanged);
    _cashAmountCtrl.addListener(_onAmountChanged);
    _onlineAmountCtrl.addListener(_onAmountChanged);
    _remainingAmountCtrl.addListener(_onAmountChanged);
  }

  /// Per-line metal must be exactly `gold` or `silver` so [SegmentedButton] shows a selection.
  String _normalizedLineMetal(String? m) {
    final x = (m ?? 'gold').trim().toLowerCase();
    return x == 'silver' ? 'silver' : 'gold';
  }

  Set<String> _chipIds(AppProvider p) =>
      _productChipsForGrid(p).map((c) => c['id']!).toSet();

  bool _canRemoveProductLine(String id, AppProvider p) {
    if (_selectedProducts.length > 1) return true;
    return !_chipIds(p).contains(id);
  }

  void _removeProductLine(String id, AppProvider p) {
    setState(() {
      _selectedProducts.remove(id);
      final chips = _productChipsForGrid(p);
      if (_selectedProducts.isEmpty && chips.isNotEmpty) {
        _selectedProducts.add(chips.first['id']!);
      }
      _syncLineFields();
    });
  }

  void _syncLineFields() {
    final toRemove =
        _lineFields.keys.where((k) => !_selectedProducts.contains(k)).toList();
    for (final k in toRemove) {
      final c = _lineFields.remove(k);
      if (c != null) {
        // Dispose after this frame so TextFields are unmounted first.
        // Sync dispose here caused exceptions + rebuild loops while fields
        // were still attached to disposed controllers.
        final toDispose = c;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          toDispose.dispose();
        });
      }
    }
    for (final id in _selectedProducts) {
      _lineFields.putIfAbsent(
        id,
        () => _SaleLineFieldControllers(
          onChanged: _onLineFieldChanged,
          initialMetal: _normalizedLineMetal(_selectedMetal),
        ),
      );
    }
    for (final c in _lineFields.values) {
      c.metalType = _normalizedLineMetal(c.metalType);
    }
    _lastLinesTotal = _linesTotal();
  }

  List<String> _orderedSelectedIds() {
    final list = _selectedProducts.toList();
    list.sort();
    return list;
  }

  double _linesTotal() {
    double s = 0;
    for (final id in _selectedProducts) {
      final line = _lineFields[id];
      if (line == null) continue;
      s += double.tryParse(line.amount.text) ?? 0;
    }
    return s;
  }

  String _labelForProductId(String id, AppProvider p) {
    if (id == 'other') return _selectedMetal == 'silver' ? 'Silver' : 'Gold';
    if (id.startsWith('custom:')) return id.substring(7);
    if (id.startsWith('api:')) {
      final rest = id.substring(4);
      for (final t in p.apiProductTypes) {
        if (t.id == rest) return t.name;
      }
      return 'Product';
    }
    return GoldProduct.byId(id).name;
  }

  List<Map<String, String>> _productChipsForGrid(AppProvider p) {
    return p.apiProductTypes
        .map((t) => {
              'id': 'api:${t.id}',
              'name': t.name,
              'emoji': t.emoji,
            })
        .toList();
  }

  bool _selectionMatches(Set<String> a, Set<String> b) {
    if (a.length != b.length) return false;
    for (final e in a) {
      if (!b.contains(e)) return false;
    }
    return true;
  }

  void _maybeReselectProducts(List<Map<String, String>> chips) {
    final ids = chips.map((c) => c['id']!).toList()..sort();
    final sig = ids.join('|');
    if (sig == _productChipsSig) return;
    _productChipsSig = sig;

    final idSet = ids.toSet();
    // In edit mode, keep selected line keys even if they are not present in the
    // current chip list (legacy/custom keys), otherwise prefilled lines get
    // replaced right after rendering.
    final kept = _editingTxnId != null
        ? _selectedProducts.toSet()
        : _selectedProducts.where(idSet.contains).toSet();
    final next = kept.isNotEmpty
        ? kept
        : (ids.isNotEmpty ? {ids.first} : <String>{});

    if (!_selectionMatches(_selectedProducts, next)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _selectedProducts
            ..clear()
            ..addAll(next);
          _syncLineFields();
        });
      });
    }
  }

  void _onAmountChanged() {
    setState(() {});
  }

  /// Line fields: only refresh totals / payment row when total actually changes
  /// (avoids setState spam on weight-only edits).
  void _onLineFieldChanged() {
    final t = _linesTotal();
    if (t == _lastLinesTotal) return;
    _lastLinesTotal = t;
    setState(() {});
  }

  double _lastLinesTotal = 0;


  @override
  void dispose() {
    _oldGoldAmountCtrl.removeListener(_onAmountChanged);
    _oldSilverAmountCtrl.removeListener(_onAmountChanged);
    _cashAmountCtrl.removeListener(_onAmountChanged);
    _onlineAmountCtrl.removeListener(_onAmountChanged);
    _remainingAmountCtrl.removeListener(_onAmountChanged);
    for (final c in _lineFields.values) {
      c.dispose();
    }
    _lineFields.clear();
    _cashAmountCtrl.dispose();
    _onlineAmountCtrl.dispose();
    _remainingAmountCtrl.dispose();
    _customerNameCtrl.dispose();
    _customerPhoneCtrl.dispose();
    _billCtrl.dispose();
    _noteCtrl.dispose();
    _oldGoldWeightCtrl.dispose();
    _oldGoldAmountCtrl.dispose();
    _oldSilverWeightCtrl.dispose();
    _oldSilverAmountCtrl.dispose();
    _pageScrollCtrl.dispose();
    super.dispose();
  }

  String _selectedProductsLabel(List<Map<String, String>> chips) {
    final idToName = {
      for (final c in chips) c['id']!: c['name']!,
    };
    final names = _selectedProducts
        .map((id) =>
            idToName[id] ??
            (id.startsWith('custom:')
                ? id.substring(7)
                : (id.startsWith('api:') ? id.substring(4) : id)))
        .where((n) => n.trim().isNotEmpty)
        .toList();
    names.sort();
    return names.join(' + ');
  }

  String _fmtField(double? v) {
    if (v == null || v.abs() < 0.000001) return '';
    final s = v.toStringAsFixed(3);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  void _resetSaleForm() {
    _cashAmountCtrl.clear();
    _onlineAmountCtrl.clear();
    _remainingAmountCtrl.clear();
    _customerNameCtrl.clear();
    _customerPhoneCtrl.clear();
    _billCtrl.clear();
    _noteCtrl.clear();
    _oldGoldWeightCtrl.clear();
    _oldGoldAmountCtrl.clear();
    _oldSilverWeightCtrl.clear();
    _oldSilverAmountCtrl.clear();
    for (final c in _lineFields.values) {
      c.dispose();
    }
    _lineFields.clear();
    _date = DateTime.now();
    _editingTxnId = null;
    _productChipsSig = null;
    _selectedProducts.clear();
    _syncLineFields();
  }

  Future<void> _submit() async {
    final customerName = _customerNameCtrl.text.trim();
    final customerPhone = _customerPhoneCtrl.text.trim();
    final phoneDigits = customerPhone.replaceAll(RegExp(r'\D'), '');
    final phoneForApi = phoneDigits.isEmpty ? '0000000000' : phoneDigits;
    final bill = _billCtrl.text.trim();
    if (bill.isEmpty) {
      _snack('Enter bill number', error: true);
      return;
    }
    if (_selectedProducts.isEmpty) {
      _snack('Select at least one product', error: true);
      return;
    }

    final provider = context.read<AppProvider>();

    final lines = <SaleLineItem>[];
    double? totalWeight;
    double weightSum = 0;
    var anyWeight = false;

    for (final id in _orderedSelectedIds()) {
      final ctrls = _lineFields[id];
      if (ctrls == null) continue;
      final amt = double.tryParse(ctrls.amount.text.trim());
      if (amt == null || amt <= 0) {
        _snack(
            'Enter valid amount for ${_labelForProductId(id, provider)}',
            error: true);
        return;
      }
      double? w;
      if (ctrls.weight.text.trim().isNotEmpty) {
        w = double.tryParse(ctrls.weight.text.trim());
        if (w == null || w <= 0) {
          _snack(
              'Enter valid weight for ${_labelForProductId(id, provider)}',
              error: true);
          return;
        }
        weightSum += w;
        anyWeight = true;
      }
      lines.add(SaleLineItem(
        productKey: id,
        label: _labelForProductId(id, provider),
        metalType: ctrls.metalType,
        weightGrams: w,
        amount: amt,
      ));
    }

    if (lines.isEmpty) {
      _snack('Please enter line items', error: true);
      return;
    }

    final amt = lines.fold<double>(0, (s, l) => s + l.amount);
    if (anyWeight) totalWeight = weightSum;

    double? oldGoldWeight;
    if (_oldGoldWeightCtrl.text.isNotEmpty) {
      oldGoldWeight = double.tryParse(_oldGoldWeightCtrl.text);
    }
    double? oldGoldAmount;
    if (_oldGoldAmountCtrl.text.isNotEmpty) {
      oldGoldAmount = double.tryParse(_oldGoldAmountCtrl.text);
    }
    double? oldSilverWeight;
    if (_oldSilverWeightCtrl.text.isNotEmpty) {
      oldSilverWeight = double.tryParse(_oldSilverWeightCtrl.text);
    }
    double? oldSilverAmount;
    if (_oldSilverAmountCtrl.text.isNotEmpty) {
      oldSilverAmount = double.tryParse(_oldSilverAmountCtrl.text);
    }

    final cashText = _cashAmountCtrl.text.trim();
    final onlineText = _onlineAmountCtrl.text.trim();
    final remainingText = _remainingAmountCtrl.text.trim();

    // Cash can be negative when Old Gold value exceeds product total
    // (shop gives back cash to customer).
    final cashAmt = cashText.isEmpty ? 0.0 : double.tryParse(cashText);
    final onlineAmt = onlineText.isEmpty ? 0.0 : double.tryParse(onlineText);
    final remainingAmt =
        remainingText.isEmpty ? 0.0 : double.tryParse(remainingText);

    if (cashAmt == null || onlineAmt == null || remainingAmt == null) {
      _snack('Enter valid payment amounts', error: true);
      return;
    }
    if (onlineAmt < 0) {
      _snack('Online payment cannot be negative', error: true);
      return;
    }
    final oldValue = (oldGoldAmount ?? 0) + (oldSilverAmount ?? 0);
    // Remaining: optional manual override; otherwise auto = sale total − old − cash − online
    // (positive = customer still owes, negative = shop owes customer / refund due)
    final computedRemaining = amt - oldValue - cashAmt - onlineAmt;
    final remainingStored =
        remainingText.isEmpty ? computedRemaining : remainingAmt;

    setState(() => _loading = true);

    // Build product selection
    final chips = _productChipsForGrid(provider);
    final selectedLabel = _selectedProductsLabel(chips);
    final pk = lines.first.productKey;
    final productType = (lines.length == 1 &&
            !pk.startsWith('custom:') &&
            !pk.startsWith('api:'))
        ? pk
        : 'other';
    final customProductName =
        productType == 'other' ? selectedLabel : null;

    final note = _noteCtrl.text.trim();

    final metals = lines.map((l) => l.metalType).toSet();
    final overallMetal = metals.length == 1 ? metals.first : 'mixed';

    final inEditMode = _editingTxnId != null;
    if (inEditMode) {
      final desc = note.isEmpty ? '${selectedLabel.trim()} Sale' : note;
      final err = await provider.updateSaleTransaction(
        txnId: _editingTxnId!,
        amount: amt,
        customerName: customerName.isEmpty ? 'Customer' : customerName,
        phoneNumber: phoneForApi,
        metalType: overallMetal,
        productType: productType,
        weightGrams: totalWeight,
        description: desc.trim().isEmpty ? 'Sale' : desc,
        date: _date,
        cashAmount: cashAmt,
        onlineAmount: onlineAmt,
        remainingAmount: remainingStored.abs() > 0.01 ? remainingStored : null,
        billNo: bill,
        saleLines: lines,
        customProductName: customProductName,
        oldGoldWeight: oldGoldWeight,
        oldGoldAmount: oldGoldAmount,
        oldSilverWeight: oldSilverWeight,
        oldSilverAmount: oldSilverAmount,
      );
      if (!mounted) return;
      if (err != null) {
        setState(() => _loading = false);
        _snack(err, error: true, longMessage: err.length > 80);
        return;
      }
      setState(() {
        _loading = false;
        _resetSaleForm();
      });
      _snack('Sale updated successfully');
      return;
    }

    final ok = await provider.addSale(
      amount: amt,
      customerName: customerName.isEmpty ? 'Customer' : customerName,
      phoneNumber: phoneForApi,
      metalType: overallMetal,
      cashAmount: cashAmt,
      onlineAmount: onlineAmt,
      remainingAmount: remainingStored.abs() > 0.01 ? remainingStored : null,
      productType: productType,
      weightGrams: totalWeight,
      note: note,
      date: _date,
      billNo: bill,
      customProductName: customProductName,
      saleLines: lines,
      oldGoldWeight: oldGoldWeight,
      oldGoldAmount: oldGoldAmount,
      oldSilverWeight: oldSilverWeight,
      oldSilverAmount: oldSilverAmount,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _loading = false);
      final msg = provider.lastApiError ?? 'Failed to save sale to server';
      _snack(msg, error: true, longMessage: msg.length > 80);
      return;
    }

    setState(() {
      _loading = false;
      _resetSaleForm();
    });
    _snack('₹${NumberFormat('#,##,###').format(amt)} sale recorded!');
  }

  void _snack(String msg,
      {bool error = false, bool longMessage = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor:
          error ? AppColors.red.withOpacity(0.9) : AppColors.green.withOpacity(0.9),
      duration: Duration(seconds: longMessage ? 6 : 2),
    ));
  }

  Future<void> _pickDate() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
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
    if (d != null) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final secColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final labelColor = isDark ? AppColors.textMuted     : AppColors.lTextMuted;
    final fgColor    = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor  = isDark ? AppColors.gold400 : AppColors.gold600;
    final borderGold = isDark ? AppColors.borderGold : AppColors.lBorderGold;
    final bgInput    = isDark ? const Color(0x12FFFFFF) : const Color(0xFFFFFBEE);
    final borderGlass = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;

    return Consumer<AppProvider>(builder: (context, p, _) {
      final now = DateTime.now();
      final sales = p.transactions
          .where((t) =>
              t.isSale &&
              (((t.metalType ?? 'gold') == 'mixed') ||
                  ((t.metalType ?? 'gold') == _selectedMetal)) &&
              _isSameDay(t.date, now) &&
              !t.description.startsWith('Advance (') &&
              !t.description.startsWith('Settlement (') &&
              !t.description.startsWith('Chit Payment (') &&
              !t.description.startsWith('Old Balance Payment ('))
          .toList();

      return SingleChildScrollView(
        controller: _pageScrollCtrl,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),

            // ---- Sale Form ----
            GlassCard(
              padding: const EdgeInsets.all(20),
              borderColor: borderGold,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_editingTxnId == null ? 'RECORD SALE' : 'EDIT SALE',
                      style: TextStyle(
                          color: goldColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.8)),
                  const SizedBox(height: 18),

                  _fieldLabel('METAL TYPE', labelColor),
                  const SizedBox(height: 10),
                  _buildMetalTypeSelector(isDark, secColor, borderGlass),
                  const SizedBox(height: 14),

                  // ---- Product type ----
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: _fieldLabel('PRODUCT TYPE', labelColor)),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ProductTypesScreen(),
                            ),
                          );
                        },
                        icon: Icon(Icons.tune_rounded,
                            size: 18, color: goldColor),
                        label: Text(
                          'Manage',
                          style: TextStyle(
                            color: goldColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.only(left: 8, bottom: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildProductGrid(p, isDark, secColor, goldColor, borderGlass),
                  const SizedBox(height: 12),

                  _fieldLabel('BILL NO *', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _billCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.receipt_long_rounded,
                          size: 18, color: fgColor),
                      hintText: 'Required — numbers only (e.g. 1254)',
                    ),
                  ),
                  const SizedBox(height: 16),

                  _fieldLabel('CUSTOMER NAME (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _customerNameCtrl,
                    keyboardType: TextInputType.name,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.person_outline_rounded,
                          size: 18, color: fgColor),
                      hintText: 'Optional',
                    ),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('PHONE NUMBER (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _customerPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.phone_outlined,
                          size: 18, color: fgColor),
                      hintText: 'Optional',
                    ),
                  ),
                  const SizedBox(height: 16),

                  _fieldLabel('WEIGHT & AMOUNT (per selected product)', labelColor),
                  const SizedBox(height: 8),
                  for (final id in _orderedSelectedIds())
                    if (_lineFields[id] != null)
                      Padding(
                        key: ValueKey('sale_line_$id'),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0x12FFFFFF)
                                : const Color(0xFFFFFBEE),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: borderGold.withOpacity(0.45)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _labelForProductId(id, p),
                                      style: TextStyle(
                                        color: goldColor,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (_canRemoveProductLine(id, p))
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      tooltip: 'Remove line',
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 20,
                                        color: secColor,
                                      ),
                                      onPressed: () =>
                                          _removeProductLine(id, p),
                                    ),
                                  const SizedBox(width: 4),
                                  SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment(value: 'gold', label: Text('Gold')),
                                      ButtonSegment(value: 'silver', label: Text('Silver')),
                                    ],
                                    selected: {
                                      _normalizedLineMetal(
                                          _lineFields[id]!.metalType),
                                    },
                                    showSelectedIcon: false,
                                    onSelectionChanged: (sel) {
                                      setState(() {
                                        _lineFields[id]!.metalType = sel.first;
                                      });
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _fieldLabel(
                                            'WG (g) — optional', labelColor),
                                        const SizedBox(height: 4),
                                        TextField(
                                          controller:
                                              _lineFields[id]!.weight,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(
                                                  decimal: true),
                                          style:
                                              TextStyle(color: textColor),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            prefixIcon: Icon(
                                                Icons.scale_rounded,
                                                size: 16,
                                                color: fgColor),
                                            hintText: '0',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _fieldLabel(
                                            'AMOUNT (₹) *', labelColor),
                                        const SizedBox(height: 4),
                                        TextField(
                                          controller:
                                              _lineFields[id]!.amount,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(
                                                  decimal: true),
                                          style: TextStyle(
                                              color: textColor,
                                              fontWeight: FontWeight.w700),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            prefixIcon: Icon(
                                                Icons.currency_rupee_rounded,
                                                size: 16,
                                                color: fgColor),
                                            hintText: '0',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.gold400.withOpacity(isDark ? 0.12 : 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderGold),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'OVERALL TOTAL (₹)',
                          style: TextStyle(
                            color: labelColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Text(
                          '₹${NumberFormat('#,##,###.##').format(_linesTotal())}',
                          style: TextStyle(
                            color: goldColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('CASH PAYMENT (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _cashAmountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(
                                  Icons.payments_outlined,
                                  size: 18,
                                  color: fgColor,
                                ),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('ONLINE PAYMENT (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _onlineAmountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18,
                                  color: fgColor,
                                ),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('REMAINING (OPTIONAL) (₹)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _remainingAmountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.hourglass_bottom_rounded,
                          size: 18, color: fgColor),
                      hintText: '0.00',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      final total = _linesTotal();
                      final cash = double.tryParse(_cashAmountCtrl.text) ?? 0;
                      final online = double.tryParse(_onlineAmountCtrl.text) ?? 0;
                      final remainingManual = _remainingAmountCtrl.text.trim().isEmpty
                          ? null
                          : double.tryParse(_remainingAmountCtrl.text);
                      final oldValue = (double.tryParse(_oldGoldAmountCtrl.text) ?? 0) +
                          (double.tryParse(_oldSilverAmountCtrl.text) ?? 0);
                      if (total <= 0) return const SizedBox.shrink();
                      final autoRem = total - oldValue - cash - online;
                      final hint = remainingManual == null
                          ? (autoRem.abs() <= 0.01
                              ? 'Balanced (no remaining saved)'
                              : (autoRem > 0
                                  ? 'Auto remaining to collect: ₹${NumberFormat('#,##,###.##').format(autoRem)}'
                                  : 'Auto give back to customer: ₹${NumberFormat('#,##,###.##').format(-autoRem)}'))
                          : 'Using manual Remaining field';
                      return Text(
                        hint,
                        style: TextStyle(
                          color: AppColors.gold400,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // ---- Old metal exchange ----
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('OLD GOLD WG (g)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _oldGoldWeightCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(Icons.scale_rounded, size: 18, color: fgColor),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('OLD GOLD VALUE (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _oldGoldAmountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18, color: fgColor),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('OLD SILVER WG (g)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _oldSilverWeightCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(Icons.scale_rounded, size: 18, color: fgColor),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('OLD SILVER VALUE (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _oldSilverAmountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(color: textColor),
                              decoration: InputDecoration(
                                prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18, color: fgColor),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // ---- Note ----
                  _fieldLabel('NOTE (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.sticky_note_2_outlined,
                          size: 18, color: fgColor),
                      hintText: 'e.g. Customer name, order ID...',
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Date ----
                  _fieldLabel('SALE DATE', labelColor),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _pickDate,
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: bgInput,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderGlass),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              color: fgColor, size: 18),
                          const SizedBox(width: 10),
                          Text(DateFormat('dd MMM yyyy').format(_date),
                              style: TextStyle(color: textColor, fontSize: 15)),
                          const Spacer(),
                          Icon(Icons.arrow_drop_down, color: fgColor),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  GoldButton(
                    label: _editingTxnId == null ? 'Record Sale' : 'Update Sale',
                    icon: _editingTxnId == null
                        ? Icons.add_shopping_cart_rounded
                        : Icons.edit_rounded,
                    isLoading: _loading,
                    onTap: _loading ? null : _submit,
                  ),
                  if (_editingTxnId != null) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _loading
                          ? null
                          : () => setState(() {
                                _resetSaleForm();
                              }),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Cancel Edit'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 28),

            // ---- Sales History ----
            Text("TODAY'S SALES HISTORY",
                style: TextStyle(
                    color: goldColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8)),
            const SizedBox(height: 12),

            if (sales.isEmpty)
              GlassCard(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(children: [
                      const Text('🛍️', style: TextStyle(fontSize: 40)),
                      const SizedBox(height: 10),
                      Text(
                        "No sales recorded for today.\nRecord today's sale above!",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: secColor,
                            fontStyle: FontStyle.italic,
                            fontSize: 13),
                      ),
                    ]),
                  ),
                ),
              )
            else
              Column(
                children: sales
                    .map((txn) => _SaleTile(
                          txn: txn,
                          isDark: isDark,
                          onEdit: () => _showEditSaleDialog(txn),
                          onDelete: () => p.deleteTransaction(txn.id),
                        ))
                    .toList(),
              ),
          ],
        ),
      );
    });
  }

  Widget _buildProductGrid(
    AppProvider p,
    bool isDark,
    Color secColor,
    Color goldColor,
    Color borderGlass,
  ) {
    final chips = _productChipsForGrid(p);
    _maybeReselectProducts(chips);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'No product types in database. Tap Add Product Type or Manage.',
              style: TextStyle(color: secColor, fontSize: 12, height: 1.35),
            ),
          ),
        Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ...chips.map((prod) {
        final sel = _selectedProducts.contains(prod['id']);
        return GestureDetector(
          onTap: () => setState(() {
            final id = prod['id']!;
            if (sel) {
              if (_selectedProducts.length > 1) {
                _selectedProducts.remove(id);
              }
            } else {
              _selectedProducts.add(id);
            }
            _syncLineFields();
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: sel
                  ? AppColors.gold400.withOpacity(0.18)
                  : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(
                color: sel ? AppColors.gold400 : borderGlass,
                width: sel ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(prod['emoji']!, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 5),
                Text(prod['name']!,
                    style: TextStyle(
                        color: sel
                            ? (isDark ? AppColors.gold200 : AppColors.gold600)
                            : secColor,
                        fontSize: 12,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500)),
              ],
            ),
          ),
        );
      }).toList(),
        GestureDetector(
          onTap: _showAddServerProductType,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(50),
              border: Border.all(color: borderGlass),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 16, color: secColor),
                const SizedBox(width: 4),
                Text(
                  'Add Product Type',
                  style: TextStyle(color: secColor, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
      ],
    );
  }

  Widget _buildMetalTypeSelector(bool isDark, Color secColor, Color borderGlass) {
    final options = [
      {'id': 'gold', 'name': 'Gold', 'emoji': '🟡'},
      {'id': 'silver', 'name': 'Silver', 'emoji': '⚪'},
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((item) {
        final selected = _selectedMetal == item['id'];
        return GestureDetector(
          onTap: () => setState(() => _selectedMetal = item['id']!),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.gold400.withOpacity(0.18)
                  : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(
                color: selected ? AppColors.gold400 : borderGlass,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(item['emoji']!, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 6),
                Text(
                  item['name']!,
                  style: TextStyle(
                    color: selected
                        ? (isDark ? AppColors.gold200 : AppColors.gold600)
                        : secColor,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  /// POST /api/product-types (same as Manage screen), then refresh chips and select the new type.
  Future<void> _showAddServerProductType() async {
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (ctx) => const ProductTypeFormDialog(),
    );
    if (result == null || !mounted) return;
    final (name, emoji) = result;

    final p = context.read<AppProvider>();
    final err = await p.createProductType(name: name, emoji: emoji);
    if (!mounted) return;
    if (err != null) {
      _snack(err, error: true, longMessage: err.length > 80);
      return;
    }

    final expected = ApiProductType.encodeProductTypeField(name, emoji);
    ApiProductType? pick;
    for (final t in p.apiProductTypes) {
      if (ApiProductType.encodeProductTypeField(t.name, t.emoji) == expected) {
        pick = t;
        break;
      }
    }
    pick ??= p.apiProductTypes.isNotEmpty ? p.apiProductTypes.first : null;

    setState(() {
      if (pick != null) {
        _selectedProducts.add('api:${pick.id}');
      }
      _syncLineFields();
    });
    _snack('Product type added');
  }

  Widget _fieldLabel(String text, Color color) => Text(text,
      style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2));

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _showEditSaleDialog(AppTransaction txn) async {
    bool isGenericProductLabel(String s) {
      final t = s.trim().toLowerCase();
      return t.isEmpty ||
          t == 'product' ||
          t == 'products' ||
          t == 'product type' ||
          t == 'type manually' ||
          t == 'other';
    }

    String parseNameFromDescription(String d) {
      final t = d.trim();
      if (t.isEmpty) return '';
      final first = t.split('·').first.trim();
      if (first.isEmpty) return '';
      if (first.toLowerCase().contains('sale')) return '';
      if (RegExp(r'^\+?\d[\d\s-]{6,}$').hasMatch(first)) return '';
      if (first.toLowerCase().startsWith('bill')) return '';
      return first;
    }

    String parseNoteFromDescription(
      String d, {
      required String customer,
      required String phone,
      required String? bill,
    }) {
      final raw = d.trim();
      if (raw.isEmpty || raw.endsWith(' Sale')) return '';
      final parts =
          raw.split('·').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (parts.isEmpty) return '';
      final filtered = <String>[];
      for (final p in parts) {
        final lower = p.toLowerCase();
        if (customer.isNotEmpty && p == customer) continue;
        if (phone.isNotEmpty && p == phone) continue;
        if (bill != null && bill.isNotEmpty && lower == 'bill ${bill.toLowerCase()}') {
          continue;
        }
        filtered.add(p);
      }
      return filtered.join(' · ').trim();
    }

    final lines = (txn.saleLines != null && txn.saleLines!.isNotEmpty)
        ? txn.saleLines!
        : <SaleLineItem>[
            SaleLineItem(
              productKey: txn.productType ?? 'other',
              label: (() {
                final custom = (txn.customProductName ?? '').trim();
                if (custom.isNotEmpty) return custom;
                final name = txn.productDisplayName.trim();
                if (isGenericProductLabel(name)) {
                  final m = (txn.metalType ?? '').trim().toLowerCase();
                  return m == 'silver' ? 'Silver' : 'Gold';
                }
                return name;
              })(),
              metalType: txn.metalType ?? 'gold',
              weightGrams: txn.weightGrams,
              amount: txn.amount,
            ),
          ];
    final p = context.read<AppProvider>();

    String keyForEditLine(SaleLineItem l, int i) {
      final rawKey = l.productKey.trim();
      final rawLabel = l.label.trim();
      final lowerKey = rawKey.toLowerCase();
      final lowerLabel = rawLabel.toLowerCase();

      if (rawKey.startsWith('api:') || rawKey.startsWith('custom:')) {
        return rawKey;
      }

      // Keep legacy built-in ids stable.
      final looksBuiltIn = GoldProduct.all.any((g) => g.id == lowerKey);
      if (looksBuiltIn) return lowerKey;

      // Resolve DB product labels back to the selected chip id (`api:<id>`).
      for (final t in p.apiProductTypes) {
        final name = t.name.trim().toLowerCase();
        final encoded =
            ApiProductType.encodeProductTypeField(t.name, t.emoji).trim().toLowerCase();
        if (rawKey == t.id ||
            lowerKey == name ||
            lowerKey == encoded ||
            lowerLabel == name ||
            lowerLabel == encoded) {
          return 'api:${t.id}';
        }
      }

      var fallback = rawLabel.isNotEmpty
          ? rawLabel
          : (rawKey.isNotEmpty ? rawKey : 'Item ${i + 1}');
      if (isGenericProductLabel(fallback)) {
        fallback = l.metalType.trim().toLowerCase() == 'silver' ? 'Silver' : 'Gold';
      }
      return 'custom:$fallback';
    }

    final prefillCustomer = (txn.customerName ?? '').trim().isNotEmpty
        ? txn.customerName!.trim()
        : parseNameFromDescription(txn.description);
    final prefillPhone = (txn.customerPhone ?? '').trim();
    final prefillBill = (txn.billNo ?? '').trim();
    final prefillNote = parseNoteFromDescription(
      txn.description,
      customer: prefillCustomer,
      phone: prefillPhone,
      bill: prefillBill,
    );

    setState(() {
      _editingTxnId = txn.id;
      _date = txn.date;
      _billCtrl.text = txn.billNo ?? '';
      _customerNameCtrl.text = prefillCustomer;
      _customerPhoneCtrl.text = prefillPhone;
      _noteCtrl.text = prefillNote;
      _cashAmountCtrl.text = _fmtField(txn.cashAmount);
      _onlineAmountCtrl.text = _fmtField(txn.onlineAmount);
      _remainingAmountCtrl.text = _fmtField(txn.remainingAmount);
      _oldGoldWeightCtrl.text = _fmtField(txn.oldGoldWeight);
      _oldGoldAmountCtrl.text = _fmtField(txn.oldGoldAmount);
      _oldSilverWeightCtrl.text = _fmtField(txn.oldSilverWeight);
      _oldSilverAmountCtrl.text = _fmtField(txn.oldSilverAmount);
      final txnMetal = (txn.metalType ?? '').trim().toLowerCase();
      String preferredMetal;
      if (txnMetal == 'gold' || txnMetal == 'silver') {
        preferredMetal = txnMetal;
      } else {
        preferredMetal = 'gold';
        for (final l in lines) {
          final lm = l.metalType.trim().toLowerCase();
          if (lm == 'gold' || lm == 'silver') {
            preferredMetal = lm;
            break;
          }
        }
      }
      _selectedMetal = preferredMetal;

      _selectedProducts.clear();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final key = keyForEditLine(l, i);
        _selectedProducts.add(key);
      }
      if (_selectedProducts.isEmpty) {
        _selectedProducts.add('other');
      }
      _syncLineFields();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final key = keyForEditLine(l, i);
        final c = _lineFields[key];
        if (c == null) continue;
        c.metalType = l.metalType.trim().toLowerCase() == 'silver' ? 'silver' : 'gold';
        c.weight.text = _fmtField(l.weightGrams);
        c.amount.text = _fmtField(l.amount);
      }
    });

    if (_pageScrollCtrl.hasClients) {
      await _pageScrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    _snack('Edit mode on. Update fields and tap Update Sale.');
  }
}

// ---- Sale Tile (specialized card) ----
class _SaleTile extends StatelessWidget {
  final AppTransaction txn;
  final bool isDark;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _SaleTile({
    required this.txn,
    required this.isDark,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor    = isDark ? const Color(0x14FFFFFF) : Colors.white;
    final borderColor = isDark ? const Color(0x1AFFFFFF) : const Color(0x44D4AF37);
    final titleColor = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    // Muted alone is too faint on cards; use secondary for readable body text.
    final bodyColor  = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final metal = (txn.metalType ?? 'gold').toLowerCase();
    final isGold = metal == 'gold';
    final isMixed = metal == 'mixed';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Stack(
          children: [
            const Positioned.fill(
              left: 0,
              child: SizedBox(
                width: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: AppColors.gold400),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                      // Product icon
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2A2010), Color(0xFF1A1408)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: AppColors.gold400.withOpacity(0.4)),
                        ),
                        child: Center(
                          child: Text(
                            txn.product.emoji,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Info
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              txn.productDisplayName,
                              style: TextStyle(
                                  color: titleColor,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: (isGold ? AppColors.gold400 : Colors.blueGrey).withOpacity(0.12),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: (isGold ? AppColors.gold400 : Colors.blueGrey).withOpacity(0.45),
                                ),
                              ),
                              child: Text(
                                isMixed ? 'Buy Mixed' : (isGold ? 'Buy Gold' : 'Buy Silver'),
                                style: TextStyle(
                                  color: isMixed
                                      ? (isDark ? AppColors.gold300 : AppColors.gold600)
                                      : (isGold
                                          ? (isDark ? AppColors.gold300 : AppColors.gold600)
                                          : (isDark ? Colors.blueGrey[200] : Colors.blueGrey[700])),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            if (txn.description.isNotEmpty &&
                                txn.description != '${txn.productDisplayName} Sale')
                              Text(txn.description,
                                  style: TextStyle(color: bodyColor, fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            if ((txn.billNo ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Bill: ${txn.billNo}',
                                style: TextStyle(
                                    color: bodyColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700),
                              ),
                            ],
                            if (txn.saleLines != null &&
                                txn.saleLines!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                txn.saleLines!
                                    .map((l) {
                                      final m = (l.metalType).toLowerCase() == 'silver' ? 'Silver' : 'Gold';
                                      final w = l.weightGrams != null
                                          ? ' ${l.weightGrams}g'
                                          : '';
                                      return '$m ${l.label} ₹${formatRupeeFull(l.amount)}$w';
                                    })
                                    .join('  •  '),
                                style: TextStyle(
                                    color: bodyColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            Row(
                              children: [
                                if ((txn.saleLines == null ||
                                        txn.saleLines!.isEmpty) &&
                                    txn.weightGrams != null) ...[
                                  Text(
                                    '⚖️ ${txn.weightGrams!.toStringAsFixed(2)}g',
                                    style: TextStyle(
                                        color: isDark
                                            ? AppColors.gold300
                                            : AppColors.gold600,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  Text('  •  ',
                                      style: TextStyle(color: bodyColor, fontSize: 10)),
                                ],
                                Text(
                                  DateFormat('dd MMM yyyy').format(txn.date),
                                  style:
                                      TextStyle(color: bodyColor, fontSize: 11),
                                ),
                              ],
                            ),
                            if (txn.oldGoldAmount != null && txn.oldGoldAmount! > 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Old Gold: ₹${formatRupeeFull(txn.oldGoldAmount!)}${txn.oldGoldWeight != null ? ' (${txn.oldGoldWeight}g)' : ''}',
                                style: TextStyle(color: AppColors.gold400, fontSize: 10, fontWeight: FontWeight.w600),
                              ),
                            ],
                            if (txn.oldSilverAmount != null &&
                                txn.oldSilverAmount! > 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Old Silver: ₹${formatRupeeFull(txn.oldSilverAmount!)}${txn.oldSilverWeight != null ? ' (${txn.oldSilverWeight}g)' : ''}',
                                style: TextStyle(
                                    color: AppColors.gold400,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                            if ((txn.cashAmount ?? 0) > 0 || (txn.onlineAmount ?? 0) > 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Cash: ₹${formatRupeeFull(txn.cashAmount ?? 0)}  •  Online: ₹${formatRupeeFull(txn.onlineAmount ?? 0)}',
                                style: TextStyle(color: bodyColor, fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Amount + delete
                      Column(
                        mainAxisAlignment: MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '+₹${formatRupeeFull(txn.amount)}',
                            style: const TextStyle(
                                color: AppColors.green,
                                fontWeight: FontWeight.w800,
                                fontSize: 15),
                          ),
                          if (onEdit != null || onDelete != null) ...[
                            const SizedBox(height: 2),
                            PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              icon: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: (isDark
                                          ? AppColors.gold300
                                          : AppColors.gold500)
                                      .withOpacity(0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: (isDark
                                            ? AppColors.gold300
                                            : AppColors.gold500)
                                        .withOpacity(0.55),
                                  ),
                                ),
                                child: Icon(
                                  Icons.more_vert_rounded,
                                  size: 20,
                                  color: isDark
                                      ? AppColors.gold200
                                      : AppColors.gold600,
                                ),
                              ),
                              onSelected: (v) {
                                if (v == 'edit') {
                                  onEdit?.call();
                                } else if (v == 'delete') {
                                  _confirmDelete(context);
                                }
                              },
                              itemBuilder: (ctx) => [
                                if (onEdit != null)
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                if (onDelete != null)
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text(
                                      'Delete',
                                      style: TextStyle(color: AppColors.red),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),                     // Stack end (ClipRRect child)
        ),                     // ClipRRect end
      );                       // Container end (return statement)
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🗑️', style: TextStyle(fontSize: 34)),
            const SizedBox(height: 10),
            Text('Delete this sale?',
                style: TextStyle(
                    color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              '${txn.productDisplayName}  •  ₹${formatRupeeFull(txn.amount)}',
              style: TextStyle(
                  color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
                  fontSize: 13),
            ),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.red.withOpacity(0.15),
                    foregroundColor: AppColors.red,
                    elevation: 0,
                  ),
                  child: const Text('Delete'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (confirmed == true) onDelete?.call();
  }

}
