// lib/models/transaction_model.dart

import 'dart:convert';

enum TransactionType { sale, expense, deposit } // 'deposit' kept for legacy data migration

// ---- Gold Product Types ----
class GoldProduct {
  final String id;
  final String name;
  final String emoji;

  const GoldProduct({required this.id, required this.name, required this.emoji});

  static const List<GoldProduct> all = [
    GoldProduct(id: 'other',    name: 'Type Manually',  emoji: '✍️'),
    GoldProduct(id: 'chain',    name: 'Chain',     emoji: '⛓️'),
    GoldProduct(id: 'ring',     name: 'Ring',       emoji: '💍'),
    GoldProduct(id: 'bangle',   name: 'Bangle',    emoji: '🔴'),
    GoldProduct(id: 'necklace', name: 'Necklace',  emoji: '📿'),
    GoldProduct(id: 'earring',  name: 'Earring',   emoji: '✨'),
    GoldProduct(id: 'bracelet', name: 'Bracelet',  emoji: '🟡'),
    GoldProduct(id: 'anklet',   name: 'Anklet',    emoji: '🌟'),
    GoldProduct(id: 'pendant',  name: 'Pendant',   emoji: '💛'),
    GoldProduct(id: 'nosering', name: 'Nose Ring', emoji: '🌙'),
  ];

  static GoldProduct byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.last);
}

// ---- Expense Categories ----
class ExpenseCategory {
  final String id;
  final String name;
  final String emoji;
  final int colorValue;
  final bool isCustom;

  const ExpenseCategory({
    required this.id,
    required this.name,
    required this.emoji,
    required this.colorValue,
    this.isCustom = false,
  });

  static const List<ExpenseCategory> builtIn = [
    ExpenseCategory(id: 'salary',      name: 'Worker Salary',  emoji: '👷',  colorValue: 0xFFFFB347),
    ExpenseCategory(id: 'rent',        name: 'Shop Rent',      emoji: '🏪',  colorValue: 0xFF87CEFA),
    ExpenseCategory(id: 'maintenance', name: 'Maintenance',    emoji: '🔧',  colorValue: 0xFF98FB98),
    ExpenseCategory(id: 'wifi',        name: 'WiFi Bill',      emoji: '📶',  colorValue: 0xFFDDA0DD),
    ExpenseCategory(id: 'electricity', name: 'Electricity',    emoji: '⚡',  colorValue: 0xFFFFF176),
    ExpenseCategory(id: 'water',       name: 'Water Bill',     emoji: '💧',  colorValue: 0xFF80DEEA),
    ExpenseCategory(id: 'material',    name: 'Raw Material',   emoji: '💍',  colorValue: 0xFFD4AF37),
    ExpenseCategory(id: 'transport',   name: 'Transport',      emoji: '🚗',  colorValue: 0xFFFF8A65),
    ExpenseCategory(id: 'misc',        name: 'Miscellaneous',  emoji: '📦',  colorValue: 0xFFB0BEC5),
  ];

  static List<ExpenseCategory> _all = List.of(builtIn);

  static List<ExpenseCategory> get all => _all;

  static void setAll(List<ExpenseCategory> categories) {
    _all = categories;
  }

  /// Resolves [id] from the active list, then legacy built-ins (for old local txns),
  /// then falls back to Miscellaneous.
  static ExpenseCategory byId(String id) {
    for (final c in _all) {
      if (c.id == id) return c;
    }
    for (final c in builtIn) {
      if (c.id == id) return c;
    }
    return builtIn.last;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'colorValue': colorValue,
        'isCustom': isCustom,
      };

  factory ExpenseCategory.fromJson(Map<String, dynamic> json) => ExpenseCategory(
        id: json['id'],
        name: json['name'],
        emoji: json['emoji'],
        colorValue: json['colorValue'],
        isCustom: json['isCustom'] ?? true,
      );

  /// GET /api/expense-categories row (snake_case or camelCase). [id] is `ec_<dbId>`.
  factory ExpenseCategory.fromApiCategoryRow(Map<String, dynamic> json) {
    final idNum = json['id'];
    if (idNum == null) {
      return const ExpenseCategory(
        id: 'misc',
        name: 'Miscellaneous',
        emoji: '📦',
        colorValue: 0xFFB0BEC5,
        isCustom: true,
      );
    }
    final id = 'ec_$idNum';
    final name = (json['category_name'] ?? json['categoryName'] ?? 'Category')
        .toString()
        .trim();
    var emoji =
        (json['emoji_code'] ?? json['emojiCode'] ?? '📁').toString().trim();
    if (emoji.isEmpty) emoji = '📁';
    return ExpenseCategory(
      id: id,
      name: name.isEmpty ? 'Category' : name,
      emoji: emoji,
      colorValue: _parseApiColorHex(json['color_code'] ?? json['colorCode']),
      isCustom: true,
    );
  }

  static int _parseApiColorHex(dynamic v) {
    if (v == null) return 0xFFB0BEC5;
    var s = v.toString().trim();
    if (s.isEmpty) return 0xFFB0BEC5;
    if (s.startsWith('#')) s = s.substring(1);
    if (s.length == 6) {
      try {
        return int.parse(s, radix: 16) | 0xFF000000;
      } catch (_) {}
    }
    return 0xFFB0BEC5;
  }
}

/// One row on a multi-item sale bill (same bill number, per-product weight & amount).
class SaleLineItem {
  final String productKey; // GoldProduct.id or custom:name
  final String label; // display name
  final String metalType; // gold | silver
  final double? weightGrams;
  final double amount;

  const SaleLineItem({
    required this.productKey,
    required this.label,
    this.metalType = 'gold',
    this.weightGrams,
    required this.amount,
  });

  Map<String, dynamic> toJson() => {
        'productKey': productKey,
        'label': label,
        'metalType': metalType,
        if (weightGrams != null) 'weightGrams': weightGrams,
        'amount': amount,
      };

  factory SaleLineItem.fromJson(Map<String, dynamic> json) => SaleLineItem(
        productKey: json['productKey'] as String? ?? 'other',
        label: json['label'] as String? ?? '',
        metalType: (json['metalType'] as String?) ?? 'gold',
        weightGrams: json['weightGrams'] != null
            ? (json['weightGrams'] as num).toDouble()
            : null,
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
      );
}

// ---- Transaction ----
class AppTransaction {
  final String id;
  final TransactionType type;
  final double amount;
  final String description;
  final String categoryId;   // For expenses; for sales = productId
  final DateTime date;
  final DateTime createdAt;

  // Sales-only fields
  final String? productType;   // GoldProduct.id
  final double? weightGrams;   // weight in grams
  final String? customProductName; // when productType == 'other'
  final String? metalType; // gold | silver (sales only)
  final double? cashAmount; // split payment received in cash
  final double? onlineAmount; // split payment received online
  final double? remainingAmount; // optional remaining payable (not received yet)
  final List<Map<String, dynamic>>? remainingPayments; // partial payment history
  final String? billNo; // optional bill entry (sales)
  final List<SaleLineItem>? saleLines; // multi-product bill (optional)
  final String? customerName; // sales customer name
  final String? customerPhone; // sales customer phone

  // Old gold exchange
  final double? oldGoldWeight;
  final double? oldGoldAmount;
  final double? oldSilverWeight;
  final double? oldSilverAmount;

  /// Expense only: cash | online (legacy null treated as cash for balances)
  final String? expensePayMethod;

  AppTransaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.description,
    required this.categoryId,
    required this.date,
    required this.createdAt,
    this.productType,
    this.weightGrams,
    this.customProductName,
    this.metalType,
    this.cashAmount,
    this.onlineAmount,
    this.remainingAmount,
    this.remainingPayments,
    this.billNo,
    this.saleLines,
    this.customerName,
    this.customerPhone,
    this.oldGoldWeight,
    this.oldGoldAmount,
    this.oldSilverWeight,
    this.oldSilverAmount,
    this.expensePayMethod,
  });

  bool get isSale    => type == TransactionType.sale || type == TransactionType.deposit;
  bool get isDeposit => type == TransactionType.deposit; // legacy alias
  bool get isExpense => type == TransactionType.expense;

  /// History → Remaining tab: outstanding balance, or fully settled via receive/give payments.
  bool get showsInRemainingHistory =>
      isSale &&
      ((remainingAmount ?? 0).abs() > 0.01 ||
          (remainingPayments != null && remainingPayments!.isNotEmpty));

  ExpenseCategory get category => ExpenseCategory.byId(categoryId);

  GoldProduct get product =>
      GoldProduct.byId(productType ?? 'other');

  String get productDisplayName {
    if (saleLines != null && saleLines!.isNotEmpty) {
      return saleLines!.map((l) => l.label).join(' + ');
    }
    if (productType == 'other' && customProductName != null) {
      return customProductName!;
    }
    return product.name;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'amount': amount,
        'description': description,
        'categoryId': categoryId,
        'date': date.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        if (productType != null) 'productType': productType,
        if (weightGrams != null) 'weightGrams': weightGrams,
        if (customProductName != null) 'customProductName': customProductName,
        if (metalType != null) 'metalType': metalType,
        if (cashAmount != null) 'cashAmount': cashAmount,
        if (onlineAmount != null) 'onlineAmount': onlineAmount,
        if (remainingAmount != null) 'remainingAmount': remainingAmount,
        if (remainingPayments != null && remainingPayments!.isNotEmpty)
          'remainingPayments': remainingPayments,
        if (billNo != null) 'billNo': billNo,
        if (saleLines != null && saleLines!.isNotEmpty)
          'saleLines': saleLines!.map((e) => e.toJson()).toList(),
        if (customerName != null) 'customerName': customerName,
        if (customerPhone != null) 'customerPhone': customerPhone,
        if (oldGoldWeight != null) 'oldGoldWeight': oldGoldWeight,
        if (oldGoldAmount != null) 'oldGoldAmount': oldGoldAmount,
        if (oldSilverWeight != null) 'oldSilverWeight': oldSilverWeight,
        if (oldSilverAmount != null) 'oldSilverAmount': oldSilverAmount,
        if (expensePayMethod != null) 'expensePayMethod': expensePayMethod,
      };

  factory AppTransaction.fromJson(Map<String, dynamic> json) => AppTransaction(
        id: json['id'],
        type: TransactionType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => TransactionType.sale,
        ),
        amount: (json['amount'] as num).toDouble(),
        description: json['description'] ?? '',
        categoryId: json['categoryId'] ?? 'misc',
        date: DateTime.parse(json['date']),
        createdAt: DateTime.parse(json['createdAt']),
        productType: json['productType'],
        weightGrams: json['weightGrams'] != null
            ? (json['weightGrams'] as num).toDouble()
            : null,
        customProductName: json['customProductName'],
        metalType: json['metalType'],
        cashAmount: json['cashAmount'] != null
            ? (json['cashAmount'] as num).toDouble()
            : null,
        onlineAmount: json['onlineAmount'] != null
            ? (json['onlineAmount'] as num).toDouble()
            : null,
        remainingAmount: json['remainingAmount'] != null
            ? (json['remainingAmount'] as num).toDouble()
            : null,
        remainingPayments: (json['remainingPayments'] as List<dynamic>?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        billNo: json['billNo'],
        saleLines: json['saleLines'] != null
            ? (json['saleLines'] as List)
                .map((e) => SaleLineItem.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList()
            : null,
        customerName: json['customerName'],
        customerPhone: json['customerPhone'],
        oldGoldWeight: json['oldGoldWeight'] != null
            ? (json['oldGoldWeight'] as num).toDouble()
            : null,
        oldGoldAmount: json['oldGoldAmount'] != null
            ? (json['oldGoldAmount'] as num).toDouble()
            : null,
        oldSilverWeight: json['oldSilverWeight'] != null
            ? (json['oldSilverWeight'] as num).toDouble()
            : null,
        oldSilverAmount: json['oldSilverAmount'] != null
            ? (json['oldSilverAmount'] as num).toDouble()
            : null,
        expensePayMethod: json['expensePayMethod'],
      );

  static List<AppTransaction> decodeList(String jsonStr) {
    final List<dynamic> list = jsonDecode(jsonStr);
    return list.map((e) => AppTransaction.fromJson(e)).toList();
  }

  static String encodeList(List<AppTransaction> transactions) =>
      jsonEncode(transactions.map((t) => t.toJson()).toList());
}
