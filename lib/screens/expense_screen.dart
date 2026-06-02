// lib/screens/expense_screen.dart

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/transaction_model.dart';
import '../models/supplier.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/gold_button.dart';

class ExpenseScreen extends StatefulWidget {
  const ExpenseScreen({super.key});
  @override
  State<ExpenseScreen> createState() => _ExpenseScreenState();
}

class _ExpenseScreenState extends State<ExpenseScreen> {
  final _amountCtrl = TextEditingController();
  final _descCtrl   = TextEditingController();
  DateTime _date    = DateTime.now();
  String _selectedCat = ExpenseCategory.builtIn.first.id;
  int? _selectedSupplierId;
  String _payMethod = 'cash'; // cash | online
  bool _loading = false;

  bool _categoryNeedsRawParty(ExpenseCategory cat) {
    if (cat.id == 'material') return true;
    final lower = cat.name.toLowerCase();
    return lower.contains('raw material');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AppProvider>();
      p.fetchExpenseCategories();
      p.syncLedgerFromApi();
      p.fetchSuppliers();
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final p = context.read<AppProvider>();
    if (p.allCategories.isEmpty) {
      _snack('No expense categories loaded. Add a category or check your connection.',
          error: true);
      return;
    }
    final amt = double.tryParse(_amountCtrl.text);
    if (amt == null || amt <= 0) {
      _snack('Please enter a valid amount', error: true);
      return;
    }
    final cat = ExpenseCategory.byId(_selectedCat);
    final partyName = p.supplierById(_selectedSupplierId)?.expensePartyValue;
    if (_categoryNeedsRawParty(cat) &&
        (partyName == null || partyName.isEmpty)) {
      _snack('Please select Raw Material party', error: true);
      return;
    }
    final typedDesc = _descCtrl.text.trim();
    final baseDescription = typedDesc.isEmpty ? 'Expense' : typedDesc;
    final finalDescription = _categoryNeedsRawParty(cat)
        ? '[${partyName!}] $baseDescription'
        : baseDescription;
    setState(() => _loading = true);
    final ok = await p.addExpense(
          amount: amt,
          description: finalDescription,
          categoryId: _selectedCat,
          date: _date,
          payMethod: _payMethod,
          rawMaterialParty: _categoryNeedsRawParty(cat) ? partyName : null,
        );
    setState(() => _loading = false);
    if (ok) {
      _amountCtrl.clear();
      _descCtrl.clear();
      setState(() => _date = DateTime.now());
      _snack('₹${NumberFormat('#,##,###').format(amt)} expense recorded!');
    } else {
      final apiErr = p.lastApiError;
      _snack(
        apiErr != null && apiErr.trim().isNotEmpty
            ? apiErr
            : (_payMethod == 'online'
                ? 'Insufficient online balance!'
                : 'Insufficient cash balance!'),
        error: true,
      );
    }
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor:
          error ? AppColors.red.withOpacity(0.9) : AppColors.green.withOpacity(0.9),
      duration: const Duration(seconds: 2),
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

  // Validate category selection still exists (e.g. deleted or list switched to DB-only).
  void _ensureValidCategory(List<ExpenseCategory> cats) {
    if (cats.isEmpty) return;
    if (!cats.any((c) => c.id == _selectedCat)) {
      final id = cats.first.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _selectedCat = id);
      });
    }
  }

  void _ensureValidSupplier(List<Supplier> suppliers) {
    if (_selectedSupplierId == null) return;
    if (!suppliers.any((s) => s.id == _selectedSupplierId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _selectedSupplierId = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDark ? AppColors.textMuted     : AppColors.lTextMuted;
    final textColor  = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final secColor   = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final fgColor    = isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final goldColor  = isDark ? AppColors.gold400 : AppColors.gold600;
    final borderGold = isDark ? AppColors.borderGold : AppColors.lBorderGold;

    return Consumer<AppProvider>(builder: (context, p, _) {
      final cats = p.allCategories;
      _ensureValidCategory(cats);
      _ensureValidSupplier(p.suppliers);
      final cashOk = p.cashBalance >= 0;
      final onlineOk = p.onlineBalance >= 0;

      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Balance strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.gold400.withOpacity(0.08),
                    Colors.transparent,
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark ? AppColors.borderGold : AppColors.lBorderGold),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Opening Balance',
                      style: TextStyle(color: secColor, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    '₹ ${NumberFormat('#,##,###').format(p.openingBalance)}',
                    style: TextStyle(
                        color: goldColor, fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Cash: ₹${NumberFormat('#,##,###').format(p.cashBalance)}',
                          style: TextStyle(
                            color: cashOk ? AppColors.green : AppColors.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Online: ₹${NumberFormat('#,##,###').format(p.onlineBalance)}',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: onlineOk ? AppColors.gold500 : AppColors.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            GlassCard(
              padding: const EdgeInsets.all(20),
              borderColor: borderGold,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ADD EXPENSE',
                      style: TextStyle(
                          color: goldColor, fontSize: 11,
                          fontWeight: FontWeight.w800, letterSpacing: 1.8)),
                  const SizedBox(height: 20),

                  // ---- Category row header ----
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _label('CATEGORY', labelColor),
                      // Add new category button
                      GestureDetector(
                        onTap: () => _showAddCategorySheet(context, p, isDark),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: goldColor.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: borderGold),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_circle_outline_rounded,
                                  size: 13, color: goldColor),
                              const SizedBox(width: 4),
                              Text('Add Category',
                                  style: TextStyle(
                                      color: goldColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // ---- Category chips ----
                  if (cats.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No categories loaded from the server. Check your connection or tap Add Category.',
                        style: TextStyle(color: secColor, fontSize: 13, height: 1.35),
                      ),
                    )
                  else
                    _buildCategoryChips(
                        cats, isDark, secColor, borderGold, goldColor),
                  if (_categoryNeedsRawParty(ExpenseCategory.byId(_selectedCat))) ...[
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: _label('RAW MATERIAL PARTY', labelColor)),
                        TextButton.icon(
                          onPressed: () => _showManageRawPartiesSheet(
                              context, p, isDark, goldColor),
                          icon: Icon(Icons.tune_rounded, size: 16, color: goldColor),
                          label: Text('Manage',
                              style: TextStyle(
                                  color: goldColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (p.suppliers.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0x12FFFFFF)
                              : const Color(0xFFFFFBEE),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderGold.withOpacity(0.5)),
                        ),
                        child: Text(
                          'No parties yet. Tap Manage to add.',
                          style: TextStyle(color: secColor, fontSize: 13),
                        ),
                      )
                    else
                      DropdownButtonFormField<int>(
                        key: ValueKey(
                            'raw_suppliers_${p.suppliers.length}_${p.suppliers.map((s) => s.id).join('\u001f')}'),
                        value: p.suppliers.any((s) => s.id == _selectedSupplierId)
                            ? _selectedSupplierId
                            : null,
                        items: p.suppliers
                            .map(
                              (s) => DropdownMenuItem<int>(
                                value: s.id,
                                child: Text(
                                  s.displayLine,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedSupplierId = v),
                        decoration: const InputDecoration(
                          prefixIcon:
                              Icon(Icons.storefront_outlined, size: 20),
                          hintText: 'Select party',
                        ),
                      ),
                  ],
                  const SizedBox(height: 16),

                  _label('PAY FROM', labelColor),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Cash'),
                          selected: _payMethod == 'cash',
                          onSelected: (_) => setState(() => _payMethod = 'cash'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Online'),
                          selected: _payMethod == 'online',
                          onSelected: (_) => setState(() => _payMethod = 'online'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ---- Amount ----
                  _label('AMOUNT (₹)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                        color: textColor, fontSize: 18, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.currency_rupee_rounded, size: 20),
                      hintText: '0.00',
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Description ----
                  _label('DESCRIPTION (OPTIONAL)', labelColor),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _descCtrl,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.edit_note_rounded, size: 20),
                      hintText: _hint(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Date ----
                  _label('DATE', labelColor),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _pickDate,
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0x12FFFFFF)
                            : const Color(0xFFFFFBEE),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: isDark
                                ? AppColors.borderGlass
                                : AppColors.lBorderGlass),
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
                    label: 'Pay Expense',
                    icon: Icons.send_rounded,
                    isLoading: _loading,
                    onTap: _loading ? null : _submit,
                  ),
                ],
              ),
            ),

            // ---- Server + device-only categories (delete) ----
            if (p.managedExpenseCategories.isNotEmpty) ...[
              const SizedBox(height: 28),
              _buildCustomCategoryList(p, isDark, textColor, secColor, goldColor),
            ],
          ],
        ),
      );
    });
  }

  Widget _buildCategoryChips(List<ExpenseCategory> cats, bool isDark,
      Color secColor, Color borderGold, Color goldColor) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: cats.map((cat) {
        final sel = _selectedCat == cat.id;
        final catColor = Color(cat.colorValue);
        return GestureDetector(
          onTap: () => setState(() {
            _selectedCat = cat.id;
            if (!_categoryNeedsRawParty(cat)) {
              _selectedSupplierId = null;
            }
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: sel
                  ? catColor.withOpacity(0.18)
                  : (isDark ? const Color(0x0EFFFFFF) : Colors.white),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(
                color: sel ? catColor : (isDark ? AppColors.borderGlass : AppColors.lBorderGlass),
                width: sel ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(cat.emoji, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 5),
                Text(cat.name,
                    style: TextStyle(
                        color: sel ? catColor : secColor,
                        fontSize: 11.5,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500)),
                if (cat.isCustom) ...[
                  const SizedBox(width: 4),
                  Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(
                      color: catColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCustomCategoryList(AppProvider p, bool isDark, Color textColor,
      Color secColor, Color goldColor) {
    final isDarkMode = isDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('MY CATEGORIES',
            style: TextStyle(
                color: goldColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.8)),
        const SizedBox(height: 10),
        ...p.managedExpenseCategories.map((cat) {
          final catColor = Color(cat.colorValue);
          final bg = isDarkMode ? const Color(0x0EFFFFFF) : Colors.white;
          final border = isDarkMode ? AppColors.borderGlass : AppColors.lBorderGlass;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Container(
                  width: 38, height: 38,
                  decoration: BoxDecoration(
                    color: catColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: catColor.withOpacity(0.3)),
                  ),
                  child: Center(
                    child: Text(cat.emoji, style: const TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cat.name,
                          style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                      Text('Custom category',
                          style: TextStyle(color: secColor, fontSize: 11)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: AppColors.red, size: 20),
                  onPressed: () => _confirmDeleteCategory(p, cat),
                  tooltip: 'Delete Category',
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Future<void> _confirmDeleteCategory(AppProvider p, ExpenseCategory cat) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(cat.emoji, style: const TextStyle(fontSize: 36)),
            const SizedBox(height: 10),
            Text('Delete "${cat.name}"?',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                    fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 6),
            Text('Past expenses will show as Miscellaneous.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
                    fontSize: 12)),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: isDark ? AppColors.borderGlass : AppColors.lBorderGlass),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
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
                    side: BorderSide(color: AppColors.red.withOpacity(0.4)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Delete'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (confirmed == true) {
      await p.deleteCustomCategory(cat.id);
    }
  }

  // ---- Add Category Bottom Sheet ----
  void _showManageRawPartiesSheet(
      BuildContext context, AppProvider p, bool isDark, Color goldColor) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManageRawPartiesSheet(
        isDark: isDark,
        goldColor: goldColor,
        selectedSupplierId: _selectedSupplierId,
        onPartyAdded: (id) {
          if (!mounted) return;
          setState(() => _selectedSupplierId = id);
        },
        onDeleted: (id) {
          if (!mounted) return;
          if (_selectedSupplierId == id) {
            setState(() => _selectedSupplierId = null);
          }
        },
      ),
    );
  }

  void _showAddCategorySheet(BuildContext context, AppProvider p, bool isDark) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddCategorySheet(isDark: isDark),
    ).then((newCat) async {
      if (newCat == null) return;
      final newId = await p.addCustomCategory(
        name: newCat['name']!,
        emoji: newCat['emoji']!,
        colorValue: newCat['color'] as int,
      );
      if (!mounted) return;
      if (newId != null) {
        setState(() => _selectedCat = newId);
        _snack('Category "${newCat['name']}" added!');
      } else {
        _snack(
          p.lastApiError?.trim().isNotEmpty == true
              ? p.lastApiError!
              : 'Category name already exists or could not be saved.',
          error: true,
        );
      }
    });
  }

  String _hint() {
    final hints = {
      'salary':      'e.g. March salary for Ramesh',
      'rent':        'e.g. March shop rent',
      'maintenance': 'e.g. Showcase glass repair',
      'wifi':        'e.g. Airtel WiFi March bill',
      'electricity': 'e.g. EB bill March',
      'water':       'e.g. Water bill',
      'material':    'e.g. Gold wire purchase',
      'transport':   'e.g. Delivery charges',
      'misc':        'e.g. Office supplies',
    };
    return hints[_selectedCat] ?? 'Enter description';
  }

  Widget _label(String text, Color color) => Text(text,
      style: TextStyle(
          color: color, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2));
}

// ================================================
// Raw material parties (API suppliers) — add / edit / delete
// ================================================
class _ManageRawPartiesSheet extends StatefulWidget {
  final bool isDark;
  final Color goldColor;
  final int? selectedSupplierId;
  final void Function(int id)? onPartyAdded;
  final void Function(int id) onDeleted;

  const _ManageRawPartiesSheet({
    required this.isDark,
    required this.goldColor,
    required this.selectedSupplierId,
    this.onPartyAdded,
    required this.onDeleted,
  });

  @override
  State<_ManageRawPartiesSheet> createState() => _ManageRawPartiesSheetState();
}

class _ManageRawPartiesSheetState extends State<_ManageRawPartiesSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor:
          error ? AppColors.red.withOpacity(0.9) : AppColors.green.withOpacity(0.9),
    ));
  }

  Future<void> _addParty(AppProvider p) async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    if (name.isEmpty) {
      _toast('Enter party name', error: true);
      return;
    }
    final id = await p.addSupplier(name: name, phone: phone);
    if (!mounted) return;
    if (id == null) {
      _toast(
        p.lastApiError?.trim().isNotEmpty == true
            ? p.lastApiError!
            : 'Could not add supplier',
        error: true,
      );
      return;
    }
    _nameCtrl.clear();
    _phoneCtrl.clear();
    widget.onPartyAdded?.call(id);
    setState(() {});
    _toast('Supplier added');
  }

  Future<void> _editParty(AppProvider p, Supplier s) async {
    final nameCtrl = TextEditingController(text: s.supplierName);
    final phoneCtrl = TextEditingController(text: s.phoneNumber);
    final isDark = widget.isDark;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Edit supplier',
                  style: TextStyle(
                      color: isDark
                          ? AppColors.textPrimary
                          : AppColors.lTextPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 16)),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: TextStyle(
                    color: isDark
                        ? AppColors.textPrimary
                        : AppColors.lTextPrimary),
                decoration: const InputDecoration(
                  hintText: 'Party name',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                style: TextStyle(
                    color: isDark
                        ? AppColors.textPrimary
                        : AppColors.lTextPrimary),
                decoration: const InputDecoration(
                  hintText: 'Phone (optional)',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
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
                        backgroundColor: widget.goldColor.withOpacity(0.2),
                        foregroundColor: widget.goldColor,
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final newName = nameCtrl.text.trim();
    final newPhone = phoneCtrl.text.trim();
    // Dialog route may still be animating out; defer dispose until after build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
    if (ok != true || !mounted) return;
    if (newName.isEmpty) return;
    final saved =
        await p.updateSupplier(s.id, name: newName, phone: newPhone);
    if (!mounted) return;
    if (!saved) {
      _toast(
        p.lastApiError?.trim().isNotEmpty == true
            ? p.lastApiError!
            : 'Could not update supplier',
        error: true,
      );
      return;
    }
    setState(() {});
    _toast('Supplier updated');
  }

  Future<void> _deleteParty(AppProvider p, Supplier s) async {
    final isDark = widget.isDark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Delete "${s.supplierName}"?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: isDark
                          ? AppColors.textPrimary
                          : AppColors.lTextPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15)),
              const SizedBox(height: 16),
              Row(
                children: [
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
                      ),
                      child: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await p.deleteSupplier(s.id);
    if (!mounted) return;
    if (!ok) {
      _toast(
        p.lastApiError?.trim().isNotEmpty == true
            ? p.lastApiError!
            : 'Could not delete (may need super admin)',
        error: true,
      );
      return;
    }
    widget.onDeleted(s.id);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final bg = isDark ? const Color(0xFF141420) : Colors.white;
    final textColor = isDark ? AppColors.textPrimary : AppColors.lTextPrimary;
    final subColor =
        isDark ? AppColors.textSecondary : AppColors.lTextSecondary;
    final border = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(
                color: isDark ? AppColors.borderGold : AppColors.lBorderGold,
                width: 1),
          ),
        ),
        child: Consumer<AppProvider>(builder: (context, p, _) {
          final suppliers = p.suppliers;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: subColor.withOpacity(0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('RAW MATERIAL PARTIES',
                          style: TextStyle(
                              color: widget.goldColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      color: subColor,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      style: TextStyle(color: textColor),
                      decoration: const InputDecoration(
                        hintText: 'Party name',
                        isDense: true,
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _phoneCtrl,
                      style: TextStyle(color: textColor),
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        hintText: 'Phone (optional)',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addParty(p),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _addParty(p),
                        child: Text('Add',
                            style: TextStyle(
                                color: widget.goldColor,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: suppliers.isEmpty
                    ? Center(
                        child: Text('No suppliers yet',
                            style: TextStyle(color: subColor, fontSize: 13)),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 0, 12, 24),
                        itemCount: suppliers.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (ctx, i) {
                          final s = suppliers[i];
                          final sel = widget.selectedSupplierId == s.id;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: sel
                                  ? widget.goldColor.withOpacity(0.1)
                                  : (isDark
                                      ? const Color(0x0EFFFFFF)
                                      : Colors.white),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: sel
                                      ? widget.goldColor.withOpacity(0.4)
                                      : border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.supplierName,
                                        style: TextStyle(
                                            color: textColor,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14),
                                      ),
                                      if (s.phoneNumber.isNotEmpty)
                                        Text(
                                          s.phoneNumber,
                                          style: TextStyle(
                                              color: subColor, fontSize: 12),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(Icons.edit_outlined,
                                      size: 20, color: widget.goldColor),
                                  onPressed: () => _editParty(p, s),
                                  tooltip: 'Edit',
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 20, color: AppColors.red),
                                  onPressed: () => _deleteParty(p, s),
                                  tooltip: 'Delete',
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

// ================================================
// Add Category Bottom Sheet
// ================================================
class _AddCategorySheet extends StatefulWidget {
  final bool isDark;
  const _AddCategorySheet({required this.isDark});
  @override
  State<_AddCategorySheet> createState() => _AddCategorySheetState();
}

class _AddCategorySheetState extends State<_AddCategorySheet> {
  final _nameCtrl = TextEditingController();
  String _selectedEmoji = '🏷️';
  int _selectedColor = 0xFFFFB347;
  bool _nameError = false;

  final List<String> _emojis = [
    '🏷️','💼','🛒','🎁','🏋️','📱','🖥️','🔑','📋','🗂️',
    '🧾','💊','🎓','🏠','🍽️','✂️','🧰','🏗️','⚙️','🔩',
    '📦','🎪','🚀','💡','🔐','🛡️','🧲','📡','🎯','🌿',
  ];

  final List<int> _colors = [
    0xFFFFB347, 0xFF87CEFA, 0xFF98FB98, 0xFFDDA0DD, 0xFFFFF176,
    0xFF80DEEA, 0xFFD4AF37, 0xFFFF8A65, 0xFFB0BEC5, 0xFFEF9A9A,
    0xFF80CBC4, 0xFFA5D6A7, 0xFFCE93D8, 0xFF90CAF9, 0xFFFFCC02,
    0xFFFF7043, 0xFF26C6DA, 0xFF66BB6A, 0xFFAB47BC, 0xFF42A5F5,
  ];

  @override
  void dispose() { _nameCtrl.dispose(); super.dispose(); }

  bool get _isValid => _nameCtrl.text.trim().length >= 2;

  void _submit() {
    if (!_isValid) {
      setState(() => _nameError = true);
      return;
    }
    Navigator.pop(context, {
      'name':  _nameCtrl.text.trim(),
      'emoji': _selectedEmoji,
      'color': _selectedColor,
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark    = widget.isDark;
    final bg        = isDark ? const Color(0xFF141420) : Colors.white;
    final textColor = isDark ? AppColors.textPrimary   : AppColors.lTextPrimary;
    final labelColor = isDark ? AppColors.textMuted    : AppColors.lTextMuted;
    final goldColor = isDark ? AppColors.gold400 : AppColors.gold600;
    final borderColor = isDark ? AppColors.borderGlass : AppColors.lBorderGlass;

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(
                color: isDark ? AppColors.borderGold : AppColors.lBorderGold,
                width: 1),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: isDark ? AppColors.borderGlass : AppColors.lBorderGlass,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  // Title
                  Row(
                    children: [
                      Text('✨', style: const TextStyle(fontSize: 20)),
                      const SizedBox(width: 8),
                      Text('Add New Category',
                          style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 18)),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Preview
                  Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                      decoration: BoxDecoration(
                        color: Color(_selectedColor).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(50),
                        border: Border.all(
                            color: Color(_selectedColor).withOpacity(0.5),
                            width: 1.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_selectedEmoji,
                              style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 8),
                          Text(
                            _nameCtrl.text.isEmpty
                                ? 'Category Name'
                                : _nameCtrl.text,
                            style: TextStyle(
                                color: Color(_selectedColor),
                                fontWeight: FontWeight.w700,
                                fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Name input
                  Text('CATEGORY NAME', style: TextStyle(
                      color: labelColor, fontSize: 10,
                      fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    style: TextStyle(color: textColor),
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setState(() => _nameError = false),
                    decoration: InputDecoration(
                      hintText: 'e.g. Insurance, Generator...',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                              color: _nameError
                                  ? AppColors.red
                                  : borderColor)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                              color: _nameError ? AppColors.red : borderColor)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                              color: _nameError
                                  ? AppColors.red
                                  : goldColor,
                              width: 1.5)),
                      errorText: _nameError
                          ? 'Enter at least 2 characters'
                          : null,
                      errorStyle: const TextStyle(color: AppColors.red),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Emoji picker
                  Text('CHOOSE EMOJI', style: TextStyle(
                      color: labelColor, fontSize: 10,
                      fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 46,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: _emojis.length,
                      itemBuilder: (_, i) {
                        final em  = _emojis[i];
                        final sel = _selectedEmoji == em;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedEmoji = em),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            margin: const EdgeInsets.only(right: 8),
                            width: 44, height: 44,
                            decoration: BoxDecoration(
                              color: sel
                                  ? Color(_selectedColor).withOpacity(0.2)
                                  : (isDark
                                      ? const Color(0x0EFFFFFF)
                                      : const Color(0xFFFAF8F0)),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: sel
                                      ? Color(_selectedColor)
                                      : borderColor,
                                  width: sel ? 2 : 1),
                            ),
                            child: Center(
                              child: Text(em,
                                  style: const TextStyle(fontSize: 20)),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Color picker
                  Text('CHOOSE COLOR', style: TextStyle(
                      color: labelColor, fontSize: 10,
                      fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _colors.map((c) {
                      final sel = _selectedColor == c;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedColor = c),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 34, height: 34,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: sel ? Colors.white : Colors.transparent,
                                width: 3),
                            boxShadow: sel
                                ? [BoxShadow(
                                    color: Color(c).withOpacity(0.6),
                                    blurRadius: 8, spreadRadius: 1)]
                                : [],
                          ),
                          child: sel
                              ? const Icon(Icons.check_rounded,
                                  color: Colors.white, size: 18)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),

                  // Submit button
                  GoldButton(
                    label: 'Add Category',
                    icon: Icons.add_circle_outline_rounded,
                    onTap: _submit,
                  ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
