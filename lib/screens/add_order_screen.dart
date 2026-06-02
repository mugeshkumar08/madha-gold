import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/customer_order.dart';
import '../models/transaction_model.dart';
import '../models/api_product_type.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/gold_button.dart';
import '../widgets/product_type_form_dialog.dart';

class _OrderLineFieldControllers {
  _OrderLineFieldControllers({required this.onChanged, required String initialMetal}) {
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

class AddOrderScreen extends StatefulWidget {
  final String? prefillName;
  final String? prefillPhone;
  final CustomerOrder? editingOrder;

  const AddOrderScreen({super.key, this.prefillName, this.prefillPhone, this.editingOrder});

  @override
  State<AddOrderScreen> createState() => _AddOrderScreenState();
}

class _AddOrderScreenState extends State<AddOrderScreen> {
  final _nameCtrl           = TextEditingController();
  final _phoneCtrl          = TextEditingController();
  final _billCtrl           = TextEditingController();
  final _noteCtrl           = TextEditingController();
  final _totalAmountCtrl    = TextEditingController();
  final _advanceCashAmountCtrl  = TextEditingController();
  final _advanceOnlineAmountCtrl  = TextEditingController();
  final _oldGoldWeightCtrl  = TextEditingController();
  final _oldGoldAmountCtrl  = TextEditingController();
  final _oldSilverWeightCtrl = TextEditingController();
  final _oldSilverAmountCtrl = TextEditingController();
  final _weightCtrl         = TextEditingController();

  DateTime _date = DateTime.now();
  String _selectedMetal = 'gold'; // default for new lines
  final Set<String> _selectedProducts = {};
  bool _loading = false;
  final Map<String, _OrderLineFieldControllers> _lineFields = {};
  double _lastLinesTotal = 0;
  double _lastLinesWeightTotal = 0;
  String? _orderProductChipsSig;
  double? _prefillWeightFallback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppProvider>().fetchProductTypes();
    });
    // Pre-fill customer fields if navigated from customer detail
    if (widget.prefillName != null) {
      _nameCtrl.text = widget.prefillName!;
    }
    if (widget.prefillPhone != null) {
      _phoneCtrl.text = widget.prefillPhone!;
    }
    if (widget.editingOrder != null) {
      _prefillFromEditingOrder(widget.editingOrder!);
    }
    _totalAmountCtrl.addListener(_updateUI);
    _advanceCashAmountCtrl.addListener(_updateUI);
    _advanceOnlineAmountCtrl.addListener(_updateUI);
    _oldGoldAmountCtrl.addListener(_updateUI);
    _oldSilverAmountCtrl.addListener(_updateUI);
    _syncLineFields();
  }

  String _fmtNum(double? v, {int scale = 2}) {
    if (v == null) return '';
    if (v.abs() < 0.000001) return '';
    final s = v.toStringAsFixed(scale);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _normalizeMetalType(
    String? raw, {
    String fallback = 'gold',
    bool allowMixed = false,
  }) {
    final m = (raw ?? '').trim().toLowerCase();
    if (m == 'silver') return 'silver';
    if (m == 'gold') return 'gold';
    if (allowMixed && m == 'mixed') return 'mixed';
    return fallback;
  }

  void _prefillFromEditingOrder(CustomerOrder o) {
    _nameCtrl.text = o.customerName;
    _phoneCtrl.text = o.customerPhone;
    _billCtrl.text = o.billNo ?? '';
    _noteCtrl.text = o.note ?? '';
    _date = o.date;
    final lines = o.orderLines ?? const <SaleLineItem>[];
    final uniqueLineMetals = lines
        .map((l) => _normalizeMetalType(l.metalType))
        .toSet();
    final fallbackMetal = _normalizeMetalType(o.metalType, allowMixed: true);
    if (uniqueLineMetals.length == 1) {
      _selectedMetal = uniqueLineMetals.first;
    } else if (uniqueLineMetals.length > 1) {
      _selectedMetal = 'mixed';
    } else {
      _selectedMetal = fallbackMetal;
    }
    _advanceCashAmountCtrl.text = _fmtNum(o.advanceCashAmount);
    _advanceOnlineAmountCtrl.text = _fmtNum(o.advanceOnlineAmount);
    _oldGoldWeightCtrl.text = _fmtNum(o.oldGoldWeight, scale: 3);
    _oldGoldAmountCtrl.text = _fmtNum(o.oldGoldAmount);
    _oldSilverWeightCtrl.text = _fmtNum(o.oldSilverWeight, scale: 3);
    _oldSilverAmountCtrl.text = _fmtNum(o.oldSilverAmount);
    _prefillWeightFallback =
        (o.weightGrams != null && o.weightGrams! > 0.0001) ? o.weightGrams : null;

    _selectedProducts.clear();
    if (lines.isNotEmpty) {
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final rawKey = l.productKey.trim();
        String key;
        if (rawKey.startsWith('api:') || rawKey.startsWith('custom:')) {
          key = rawKey;
        } else if (rawKey.isNotEmpty) {
          key = 'custom:${l.label.isEmpty ? rawKey : l.label}';
        } else {
          key = 'custom:${l.label.isEmpty ? 'Item ${i + 1}' : l.label}';
        }
        _selectedProducts.add(key);
      }
    } else {
      final pt = o.productType.trim();
      if (pt.startsWith('api:')) {
        _selectedProducts.add(pt);
      } else if (pt.isNotEmpty && pt != 'other') {
        _selectedProducts.add('custom:${o.customProductName ?? pt}');
      } else {
        final fallbackLabel = (o.customProductName ?? 'Order Item').trim();
        _selectedProducts.add(
          'custom:${fallbackLabel.isEmpty ? 'Order Item' : fallbackLabel}',
        );
      }
    }
    _syncLineFields();
    if (lines.isNotEmpty) {
      var lineWeightSum = 0.0;
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final rawKey = l.productKey.trim();
        final key = rawKey.startsWith('api:') || rawKey.startsWith('custom:')
            ? rawKey
            : (rawKey.isNotEmpty
                ? 'custom:${l.label.isEmpty ? rawKey : l.label}'
                : 'custom:${l.label.isEmpty ? 'Item ${i + 1}' : l.label}');
        final c = _lineFields[key];
        if (c == null) continue;
        c.metalType = _normalizeMetalType(l.metalType, fallback: _selectedMetal);
        c.weight.text = _fmtNum(l.weightGrams, scale: 3);
        c.amount.text = _fmtNum(l.amount);
        if ((l.weightGrams ?? 0) > 0.0001) {
          lineWeightSum += l.weightGrams!;
        }
      }
      if (lineWeightSum > 0.0001) {
        _prefillWeightFallback = lineWeightSum;
      }
    } else if (_selectedProducts.isNotEmpty) {
      final key = _selectedProducts.first;
      final c = _lineFields[key];
      if (c != null) {
        c.metalType = _normalizeMetalType(o.metalType, fallback: _selectedMetal);
        c.weight.text = _fmtNum(o.weightGrams, scale: 3);
        c.amount.text = _fmtNum(o.totalAmount);
      }
    }

    // If line-level grams are missing but order has total grams, still prefill total.
    if (_weightCtrl.text.trim().isEmpty && (o.weightGrams ?? 0) > 0) {
      _weightCtrl.text = _fmtNum(o.weightGrams, scale: 3);
    }
  }

  void _updateUI() => setState(() {});

  void _syncLineFields() {
    final active = <String>{..._selectedProducts};

    final toRemove = _lineFields.keys.where((k) => !active.contains(k)).toList();
    for (final k in toRemove) {
      final c = _lineFields.remove(k);
      if (c != null) {
        final toDispose = c;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          toDispose.dispose();
        });
      }
    }

    for (final id in active) {
      _lineFields.putIfAbsent(
        id,
        () => _OrderLineFieldControllers(
          onChanged: _onLineFieldChanged,
          initialMetal: _selectedMetal == 'silver' ? 'silver' : 'gold',
        ),
      );
    }

    final t = _linesTotal();
    final w = _linesWeightTotal();
    _applyComputedTotals(totalAmount: t, totalWeight: w, force: true);
    _lastLinesTotal = t;
    _lastLinesWeightTotal = w;
  }

  String _labelForProductId(String id, AppProvider p) {
    if (id.startsWith('custom:')) return id.substring(7);
    if (id.startsWith('api:')) {
      final rest = id.substring(4);
      for (final t in p.apiProductTypes) {
        if (t.id == rest) return t.name;
      }
      return 'Product';
    }
    return id;
  }

  void _maybeReselectOrderProducts(List<Map<String, String>> chips) {
    final ids = chips.map((c) => c['id']!).toList()..sort();
    final sig = ids.join('|');
    if (sig == _orderProductChipsSig) return;
    _orderProductChipsSig = sig;
    final idSet = ids.toSet();
    final kept = _selectedProducts
        .where((id) => idSet.contains(id) || id.startsWith('custom:'))
        .toSet();
    final next = kept.isNotEmpty
        ? kept
        : (ids.isNotEmpty ? {ids.first} : <String>{});
    if (next.length != _selectedProducts.length ||
        !next.every(_selectedProducts.contains)) {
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

  List<String> _orderedLineIds() {
    final ids = _lineFields.keys.toList()..sort();
    return ids;
  }

  double _linesTotal() {
    double s = 0;
    for (final id in _lineFields.keys) {
      final c = _lineFields[id];
      if (c == null) continue;
      final raw = c.amount.text.trim().replaceAll(',', '').replaceAll('₹', '');
      s += double.tryParse(raw) ?? 0;
    }
    return s;
  }

  double _linesWeightTotal() {
    double s = 0;
    for (final id in _lineFields.keys) {
      final c = _lineFields[id];
      if (c == null) continue;
      final raw = c.weight.text.trim().replaceAll(',', '').replaceAll('g', '');
      s += double.tryParse(raw) ?? 0;
    }
    if (s > 0.0001) return s;
    return _prefillWeightFallback ?? 0;
  }

  void _setCtrlTextIfDifferent(TextEditingController ctrl, String next) {
    if (ctrl.text == next) return;
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _applyComputedTotals({
    required double totalAmount,
    required double totalWeight,
    bool force = false,
  }) {
    final tStr = totalAmount == 0 ? '' : totalAmount.toStringAsFixed(2);
    final wStr = totalWeight == 0 ? '' : totalWeight.toStringAsFixed(3);

    if (force || totalAmount != _lastLinesTotal) {
      _setCtrlTextIfDifferent(_totalAmountCtrl, tStr);
    }
    if (force || totalWeight != _lastLinesWeightTotal) {
      _setCtrlTextIfDifferent(_weightCtrl, wStr);
    }
  }

  void _onLineFieldChanged() {
    _prefillWeightFallback = null;
    final t = _linesTotal();
    final w = _linesWeightTotal();
    final changed = (t != _lastLinesTotal) || (w != _lastLinesWeightTotal);
    _applyComputedTotals(totalAmount: t, totalWeight: w);
    _lastLinesTotal = t;
    _lastLinesWeightTotal = w;
    if (changed) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _billCtrl.dispose();
    _noteCtrl.dispose();
    _totalAmountCtrl.dispose();
    _advanceCashAmountCtrl.dispose();
    _advanceOnlineAmountCtrl.dispose();
    _oldGoldWeightCtrl.dispose();
    _oldGoldAmountCtrl.dispose();
    _oldSilverWeightCtrl.dispose();
    _oldSilverAmountCtrl.dispose();
    _weightCtrl.dispose();
    for (final c in _lineFields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _snack('Please enter customer name', error: true);
      return;
    }

    final billNo = _billCtrl.text.trim();
    final note = _noteCtrl.text.trim();

    final total = double.tryParse(_totalAmountCtrl.text);
    if (total == null || total <= 0) {
      _snack('Please enter valid total item amount', error: true);
      return;
    }

    final advanceCash = _advanceCashAmountCtrl.text.trim().isEmpty
        ? 0.0
        : (double.tryParse(_advanceCashAmountCtrl.text) ?? -1);
    final advanceOnline = _advanceOnlineAmountCtrl.text.trim().isEmpty
        ? 0.0
        : (double.tryParse(_advanceOnlineAmountCtrl.text) ?? -1);
    if (advanceCash < 0 || advanceOnline < 0) {
      _snack('Please enter valid advance amounts', error: true);
      return;
    }
    final advance = advanceCash + advanceOnline;
    final oldGoldAmt = _oldGoldAmountCtrl.text.trim().isEmpty
        ? 0.0
        : (double.tryParse(_oldGoldAmountCtrl.text) ?? -1);
    final oldSilverAmt = _oldSilverAmountCtrl.text.trim().isEmpty
        ? 0.0
        : (double.tryParse(_oldSilverAmountCtrl.text) ?? -1);
    if (oldGoldAmt < 0 || oldSilverAmt < 0) {
      _snack('Please enter valid Old Gold / Old Silver values', error: true);
      return;
    }

    if (advance + oldGoldAmt + oldSilverAmt > total) {
      _snack(
          'Advance, Old Gold, and Old Silver combined cannot exceed Total Amount',
          error: true);
      return;
    }

    if (_selectedProducts.isEmpty) {
      _snack('Please select at least one product type from the database', error: true);
      return;
    }

    final provider = context.read<AppProvider>();
    final selectedNames = <String>[];
    for (final id in _selectedProducts) {
      selectedNames.add(_labelForProductId(id, provider));
    }
    selectedNames.removeWhere((e) => e.isEmpty);
    final uniqueNames = selectedNames.toSet().toList()..sort();

    String productType = 'other';
    String? customProductName;
    if (_selectedProducts.length == 1) {
      final only = _selectedProducts.first;
      if (only.startsWith('api:')) {
        productType = only;
      } else {
        productType = 'other';
        customProductName = _labelForProductId(only, provider);
      }
    } else {
      customProductName = uniqueNames.join(' + ');
    }

    final orderLines = <SaleLineItem>[];
    for (final id in _orderedLineIds()) {
      final c = _lineFields[id];
      if (c == null) continue;
      final rawAmt = c.amount.text.trim().replaceAll(',', '').replaceAll('₹', '');
      final amt = double.tryParse(rawAmt) ?? 0;
      final rawW = c.weight.text.trim().replaceAll(',', '').replaceAll('g', '');
      final w = rawW.isEmpty ? null : double.tryParse(rawW);
      if (amt <= 0 && (w == null || w <= 0)) continue;
      orderLines.add(SaleLineItem(
        productKey: id,
        label: _labelForProductId(id, provider),
        metalType: c.metalType,
        weightGrams: (w != null && w > 0) ? w : null,
        amount: amt,
      ));
    }

    setState(() => _loading = true);

    final metals = orderLines.map((l) => l.metalType).toSet();
    final overallMetal = metals.length == 1 ? metals.first : 'mixed';

    final err = widget.editingOrder == null
        ? await provider.addCustomerOrder(
            customerName: name,
            customerPhone: _phoneCtrl.text.trim(),
            billNo: billNo.isEmpty ? null : billNo,
            note: note.isEmpty ? null : note,
            date: _date,
            productType: productType,
            metalType: overallMetal,
            customProductName: customProductName,
            weightGrams: double.tryParse(_weightCtrl.text),
            totalAmount: total,
            orderLines: orderLines.isEmpty ? null : orderLines,
            advanceCashAmount: advanceCash,
            advanceOnlineAmount: advanceOnline,
            oldGoldWeight: double.tryParse(_oldGoldWeightCtrl.text),
            oldGoldAmount: oldGoldAmt > 0 ? oldGoldAmt : null,
            oldSilverWeight: double.tryParse(_oldSilverWeightCtrl.text),
            oldSilverAmount: oldSilverAmt > 0 ? oldSilverAmt : null,
          )
        : await provider.updateCustomerOrderFull(
            orderId: widget.editingOrder!.id,
            customerName: name,
            customerPhone: _phoneCtrl.text.trim(),
            billNo: billNo.isEmpty ? null : billNo,
            note: note.isEmpty ? null : note,
            date: _date,
            productType: productType,
            metalType: overallMetal,
            customProductName: customProductName,
            weightGrams: double.tryParse(_weightCtrl.text),
            totalAmount: total,
            orderLines: orderLines.isEmpty ? null : orderLines,
            advanceCashAmount: advanceCash,
            advanceOnlineAmount: advanceOnline,
            oldGoldWeight: double.tryParse(_oldGoldWeightCtrl.text),
            oldGoldAmount: oldGoldAmt > 0 ? oldGoldAmt : null,
            oldSilverWeight: double.tryParse(_oldSilverWeightCtrl.text),
            oldSilverAmount: oldSilverAmt > 0 ? oldSilverAmt : null,
          );

    if (!mounted) return;
    setState(() => _loading = false);

    if (err != null) {
      _snack(err, error: true, longMessage: err.length > 80);
      return;
    }

    Navigator.pop(context);
    _snack(widget.editingOrder == null
        ? 'Order added successfully for $name'
        : 'Order updated successfully for $name');
  }

  void _snack(String msg, {bool error = false, bool longMessage = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.red.withOpacity(0.9) : AppColors.green.withOpacity(0.9),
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
    final provider = context.watch<AppProvider>();
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final secColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final labelColor = isDark ? AppColors.textMuted     : AppColors.lTextMuted;
    final fgColor    = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor  = isDark ? AppColors.gold400 : AppColors.gold600;
    final borderGlass = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;

    final total = double.tryParse(_totalAmountCtrl.text) ?? 0;
    final advCash = double.tryParse(_advanceCashAmountCtrl.text) ?? 0;
    final advOnline = double.tryParse(_advanceOnlineAmountCtrl.text) ?? 0;
    final adv = advCash + advOnline;
    final oldG = double.tryParse(_oldGoldAmountCtrl.text) ?? 0;
    final oldS = double.tryParse(_oldSilverAmountCtrl.text) ?? 0;
    final pending = total - adv - oldG - oldS;

    return Scaffold(
      backgroundColor: isDark ? AppColors.bgBase : AppColors.lBgBase,
      appBar: AppBar(
        title: Text(
          widget.editingOrder != null
              ? 'Edit Order'
              : (widget.prefillName != null
                  ? 'New Order for ${widget.prefillName}'
                  : 'New Order'),
          style: TextStyle(color: goldColor, fontSize: 17, fontWeight: FontWeight.bold),
        ),
        backgroundColor: isDark ? AppColors.bgBase : AppColors.lBgBase,
        elevation: 0,
        iconTheme: IconThemeData(color: goldColor),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('CUSTOMER DETAILS', style: _labelStyle(goldColor)),
                  const SizedBox(height: 16),
                  
                  _fieldLabel('NAME *', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    style: TextStyle(color: textColor),
                    textCapitalization: TextCapitalization.words,
                    readOnly: widget.prefillName != null && widget.editingOrder == null,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.person, size: 18, color: fgColor),
                      hintText: 'Customer Name',
                      suffixIcon: widget.prefillName != null && widget.editingOrder == null
                          ? const Icon(Icons.lock_outline, size: 16)
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),
                  
                  _fieldLabel('PHONE', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _phoneCtrl,
                    style: TextStyle(color: textColor),
                    keyboardType: TextInputType.phone,
                    readOnly: widget.prefillPhone != null && widget.editingOrder == null,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.phone, size: 18, color: fgColor),
                      hintText: '10-digit number',
                      suffixIcon: widget.prefillPhone != null && widget.editingOrder == null
                          ? const Icon(Icons.lock_outline, size: 16)
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),

                  _fieldLabel('BILL NO (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _billCtrl,
                    keyboardType: TextInputType.text,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.receipt_long_rounded, size: 18, color: fgColor),
                      hintText: 'e.g. 1254',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            
            GlassCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PRODUCT & VALUES', style: _labelStyle(goldColor)),
                  const SizedBox(height: 16),

                  _fieldLabel('METAL TYPE *', labelColor),
                  const SizedBox(height: 10),
                  _buildMetalTypeSelector(isDark, secColor, borderGlass),
                  const SizedBox(height: 16),

                  _fieldLabel('PRODUCT *', labelColor),
                  const SizedBox(height: 10),
                  _buildProductGrid(
                    provider,
                    isDark,
                    secColor,
                    goldColor,
                    borderGlass,
                  ),
                  const SizedBox(height: 16),

                  _fieldLabel('ITEM DETAILS', labelColor),
                  const SizedBox(height: 8),
                  Column(
                    children: [
                      for (final id in _orderedLineIds()) ...[
                        GlassCard(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _labelForProductId(id, provider),
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment(value: 'gold', label: Text('Gold')),
                                      ButtonSegment(value: 'silver', label: Text('Silver')),
                                    ],
                                    selected: {_lineFields[id]!.metalType},
                                    showSelectedIcon: false,
                                    onSelectionChanged: (sel) {
                                      setState(() {
                                        _lineFields[id]!.metalType = sel.first;
                                      });
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _lineFields[id]!.weight,
                                      style: TextStyle(color: textColor),
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        hintText: 'Grams (g)',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _lineFields[id]!.amount,
                                      style: TextStyle(color: textColor),
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        prefixIcon: Icon(Icons.currency_rupee),
                                        hintText: 'Amount (₹)',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),

                  const SizedBox(height: 6),
                  _fieldLabel('TOTAL WEIGHT (g)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _weightCtrl,
                    readOnly: true,
                    style: TextStyle(color: textColor),
                    decoration: const InputDecoration(hintText: '0.000'),
                  ),
                  const SizedBox(height: 16),

                  _fieldLabel('TOTAL AMOUNT (₹) *', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _totalAmountCtrl,
                    readOnly: true,
                    style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), hintText: '0.00'),
                  ),
                  const SizedBox(height: 20),

                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('ADVANCE CASH (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _advanceCashAmountCtrl,
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(prefixIcon: Icon(Icons.payments), hintText: '0.00'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('ADVANCE ONLINE (₹)', labelColor),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _advanceOnlineAmountCtrl,
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(prefixIcon: Icon(Icons.account_balance_wallet_outlined), hintText: '0.00'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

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
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(hintText: '0.00'),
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
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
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
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(hintText: '0.00'),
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
                              style: TextStyle(color: textColor),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                                hintText: '0.00',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.gold400.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Pending Balance:', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text('₹${NumberFormat('#,##,###').format(pending > 0 ? pending : 0)}', style: TextStyle(color: AppColors.red, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---- Note ----
                  _fieldLabel('NOTE (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.sticky_note_2_outlined, size: 18, color: fgColor),
                      hintText: 'e.g. Customer reference...',
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Date ----
                  _fieldLabel('ORDER DATE', labelColor),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _pickDate,
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0x12FFFFFF) : const Color(0xFFFFFBEE),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderGlass),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.calendar_today_outlined, color: fgColor, size: 18),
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
                    label: widget.editingOrder == null ? 'Create Order' : 'Update Order',
                    icon: Icons.check_circle_outline,
                    isLoading: _loading,
                    onTap: _loading ? null : _submit,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductGrid(
    AppProvider appProvider,
    bool isDark,
    Color secColor,
    Color goldColor,
    Color borderGlass,
  ) {
    final chips = appProvider.apiProductTypes
        .map((t) => {
              'id': 'api:${t.id}',
              'name': t.name,
              'emoji': t.emoji,
            })
        .toList();

    _maybeReselectOrderProducts(chips);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'No product types in database. Tap Add Product Type or open Manage.',
              style: TextStyle(color: secColor, fontSize: 12, height: 1.35),
            ),
          ),
        Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ...chips.map((prod) {
        final id = prod['id']!;
        final sel = _selectedProducts.contains(id);
        return GestureDetector(
          onTap: () => setState(() {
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
              color: sel ? AppColors.gold400.withOpacity(0.18) : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(color: sel ? AppColors.gold400 : borderGlass, width: sel ? 1.5 : 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(prod['emoji']!, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 5),
                Text(prod['name']!, style: TextStyle(color: sel ? (isDark ? AppColors.gold200 : AppColors.gold600) : secColor, fontSize: 12, fontWeight: sel ? FontWeight.w700 : FontWeight.w500)),
              ],
            ),
          ),
        );
      }).toList(),
        GestureDetector(
          onTap: () => _showAddServerProductType(appProvider),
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

  Future<void> _showAddServerProductType(AppProvider p) async {
    final result = await showDialog<(String, String)?>(
      context: context,
      builder: (ctx) => const ProductTypeFormDialog(),
    );
    if (result == null || !mounted) return;
    final (name, emoji) = result;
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

  Widget _buildMetalTypeSelector(bool isDark, Color secColor, Color borderGlass) {
    final options = [
      {'id': 'gold', 'name': 'Gold', 'emoji': '🟡'},
      {'id': 'silver', 'name': 'Silver', 'emoji': '⚪'},
      {'id': 'mixed', 'name': 'Mixed', 'emoji': '🟤'},
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((item) {
        final selected = _selectedMetal == item['id'];
        final isMixedChip = item['id'] == 'mixed';
        final enabled = !isMixedChip || _selectedMetal == 'mixed';
        return GestureDetector(
          onTap: !enabled
              ? null
              : () => setState(() => _selectedMetal = item['id']!),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.gold400.withOpacity(0.18)
                  : (!enabled
                      ? (isDark ? const Color(0x08FFFFFF) : const Color(0xFFF7F7F7))
                      : (isDark ? const Color(0x0EFFFFFF) : Colors.white)),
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
                        : (!enabled
                            ? secColor.withOpacity(0.55)
                            : secColor),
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

  TextStyle _labelStyle(Color gold) => TextStyle(color: gold, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5);
  Widget _fieldLabel(String text, Color color) => Text(text, style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1.2));

}
