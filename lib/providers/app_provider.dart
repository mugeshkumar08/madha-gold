// lib/providers/app_provider.dart

import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../core/app_config.dart';
import '../models/api_product_type.dart';
import '../models/transaction_model.dart';
import '../models/customer_order.dart';
import '../models/chit_entry.dart';
import '../models/old_balance_entry.dart';
import '../models/supplier.dart';
import '../services/storage_service.dart';
import '../utils/api_date_parse.dart';

/// Avoid showing raw login emails (e.g. admin@madha.com) as the dashboard greeting.
String _sanitizeDisplayUserName(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return 'Admin';
  if (t.contains('@')) return 'Admin';
  return t;
}

class AppProvider extends ChangeNotifier {
  final StorageService _storage = StorageService();
  final _uuid = const Uuid();

  List<AppTransaction> _transactions = [];
  List<CustomerOrder> _orders = [];
  List<ChitEntry> _chitEntries = [];
  List<OldBalanceEntry> _oldBalanceEntries = [];
  List<ExpenseCategory> _customCategories = [];
  List<ExpenseCategory> _apiExpenseCategories = [];

  /// After a successful GET /api/expense-categories, the picker uses DB rows only
  /// (plus device-only custom_*), not hardcoded built-ins.
  bool _expenseCategoriesServerSynced = false;
  bool _isLoading = true;
  String _loggedInUser = 'Admin';
  /// Set in [init] from stored auth token (sync read).
  bool _sessionHasToken = false;
  String? _lastApiError;
  bool _isDark = true;
  int _currentTab = 0;
  double _cashBalanceAdjustment = 0;
  double _onlineBalanceAdjustment = 0;
  double _goldSpotPricePerGram = 0;
  double _silverSpotPricePerGram = 0;
  List<Map<String, dynamic>> _spotRateHistory = [];
  /// Normalized rows from GET /api/metal-rates (for Reports → Rates edit/delete).
  List<Map<String, dynamic>> _metalRatesApiRows = [];
  List<Map<String, dynamic>> _selfBalanceTransfers = [];
  List<Supplier> _suppliers = [];
  List<ApiProductType> _apiProductTypes = [];

  /// Chit API requires `totalAmount` > 0. The server does not store a chit goal;
  /// when the app has no target, we still send this so validation passes (no backend change).
  static const double _chitApiTotalAmountSentinel = 0.01;

  List<AppTransaction> get transactions => List.unmodifiable(_transactions);
  List<CustomerOrder> get orders => List.unmodifiable(_orders);
  List<ChitEntry> get chitEntries => List.unmodifiable(_chitEntries);
  List<OldBalanceEntry> get oldBalanceEntries =>
      List.unmodifiable(_oldBalanceEntries);
  List<ExpenseCategory> get customCategories =>
      List.unmodifiable(_customCategories);

  /// Server-backed + locally added categories (for manage / delete list on Expense page).
  List<ExpenseCategory> get managedExpenseCategories =>
      List.unmodifiable([..._apiExpenseCategories, ..._customCategories]);
  List<ExpenseCategory> get allCategories => ExpenseCategory.all;
  bool get isLoading => _isLoading;
  String get loggedInUser => _loggedInUser;
  /// True when a bearer token exists — History can prefer server-backed rows.
  bool get hasSessionToken => _sessionHasToken;
  String? get lastApiError => _lastApiError;
  bool get isDark => _isDark;
  int get currentTab => _currentTab;
  ThemeMode get themeMode => _isDark ? ThemeMode.dark : ThemeMode.light;

  double get goldSpotPricePerGram => _goldSpotPricePerGram;
  double get silverSpotPricePerGram => _silverSpotPricePerGram;
  List<Map<String, dynamic>> get spotRateHistory =>
      List.unmodifiable(_spotRateHistory);
  List<Map<String, dynamic>> get metalRatesApiRows =>
      List.unmodifiable(_metalRatesApiRows);
  List<Map<String, dynamic>> get selfBalanceTransfers =>
      List.unmodifiable(_selfBalanceTransfers);
  List<Supplier> get suppliers => List.unmodifiable(_suppliers);

  Supplier? supplierById(int? id) {
    if (id == null) return null;
    for (final s in _suppliers) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<ApiProductType> get apiProductTypes =>
      List.unmodifiable(_apiProductTypes);
  // ---- Computed balances ----
  double get totalSales =>
      _transactions.where((t) => t.isSale).fold(0, (s, t) => s + t.amount);

  /// Cash in from sales minus cash out from expenses (before manual adjustment).
  double get _txnCashNet {
    double inflow = 0, outflow = 0;
    for (final t in _transactions) {
      if (t.isSale) {
        if (t.cashAmount != null) {
          inflow += t.cashAmount!;
        } else if (t.onlineAmount != null) {
          // split sale: online portion excluded from cash
        } else {
          inflow += t.amount;
        }
      } else if (t.isExpense) {
        final m = t.expensePayMethod ?? 'cash';
        if (m == 'cash') outflow += t.amount;
      }
    }
    return inflow - outflow;
  }

  /// Online in from sales minus online expenses.
  double get _txnOnlineNet {
    double inflow = 0, outflow = 0;
    for (final t in _transactions) {
      if (t.isSale) {
        inflow += (t.onlineAmount ?? 0);
      } else if (t.isExpense && t.expensePayMethod == 'online') {
        outflow += t.amount;
      }
    }
    return inflow - outflow;
  }

  double get cashBalance => _cashBalanceAdjustment + _txnCashNet;

  double get onlineBalance => _onlineBalanceAdjustment + _txnOnlineNet;

  /// Shown as "Opening Balance" on home.
  /// Per requirement: Online payments affect only [onlineBalance];
  /// Opening Balance reflects cash side only.
  double get openingBalance => cashBalance;

  double get totalExpenses =>
      _transactions.where((t) => t.isExpense).fold(0, (s, t) => s + t.amount);

  double get availableBalance => totalSales - totalExpenses;

  // Kept for compatibility with screens that use totalDeposited
  double get totalDeposited => totalSales;

  // ---- Init ----
  Future<void> init() async {
    _isLoading = true;
    _apiExpenseCategories = [];
    _expenseCategoriesServerSynced = false;
    _transactions = await _storage.loadTransactions();
    _orders = await _storage.loadOrders();
    _chitEntries = await _storage.loadChitEntries();
    _oldBalanceEntries = await _storage.loadOldBalanceEntries();
    _customCategories = await _storage.loadCustomCategories();
    final user = await _storage.getLoggedInUser();
    if (user != null) _loggedInUser = _sanitizeDisplayUserName(user);
    final savedTheme = await _storage.loadTheme();
    _isDark = savedTheme;
    _cashBalanceAdjustment = await _storage.loadCashBalanceAdjustment();
    _onlineBalanceAdjustment = await _storage.loadOnlineBalanceAdjustment();
    _goldSpotPricePerGram = await _storage.loadGoldSpotPricePerGram();
    _silverSpotPricePerGram = await _storage.loadSilverSpotPricePerGram();
    _spotRateHistory = await _storage.loadSpotRateHistory();
    _selfBalanceTransfers = await _storage.loadSelfBalanceTransfers();
    _suppliers = [];
    _rebuildCategoryList();
    _isLoading = false;
    notifyListeners();

    final tok = await _storage.getAuthToken();
    _sessionHasToken = tok != null && tok.trim().isNotEmpty;
    if (_sessionHasToken) {
      // Pull sales + expenses from API first so History / Reports match the server.
      await syncLedgerFromApi();
      fetchProductTypes();
      fetchOrders();
      fetchExpenseCategories();
      fetchSuppliers();
      fetchCurrentMetalRatesFromApi();
      syncStoreBalanceFromApi();
      fetchSelfBalanceTransferHistory();
    }
  }

  /// Loads sales then expenses from the API so merges stay consistent (History / Reports).
  ///
  /// Also refreshes chit + old-balance lists so locally mirrored “Chit Payment …” /
  /// “Old Balance Payment …” [AppTransaction] rows can be pruned when the server has
  /// no data (device cache would otherwise still show them after a DB wipe).
  Future<void> syncLedgerFromApi() async {
    await fetchSales();
    await fetchExpenses();
    await fetchChits();
    await fetchOldBalances();
    await _pruneSyntheticChitOldBalanceSaleTxns();
  }

  /// Removes device-only sale rows created by [_recordChitPaymentSale] /
  /// [_recordOldBalancePaymentSale] when the server has no chits / no old-balance rows.
  Future<void> _pruneSyntheticChitOldBalanceSaleTxns() async {
    final dropChit = _chitEntries.isEmpty;
    final dropOb = _oldBalanceEntries.isEmpty;
    if (!dropChit && !dropOb) return;
    final before = _transactions.length;
    _transactions.removeWhere((t) {
      if (!t.isSale || t.id.startsWith('api_sale:')) return false;
      final d = t.description;
      if (dropChit && d.startsWith('Chit Payment (')) return true;
      if (dropOb && d.startsWith('Old Balance Payment (')) return true;
      return false;
    });
    if (_transactions.length != before) {
      await _storage.saveTransactions(_transactions);
      notifyListeners();
    }
  }

  /// GET /api/orders — replaces in-memory list when successful.
  Future<void> fetchOrders() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.ordersBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = data is List ? data : const [];
      final prevById = <String, CustomerOrder>{
        for (final o in _orders) o.id: o,
      };
      final out = <CustomerOrder>[];
      for (final e in list) {
        if (e is Map) {
          final parsed = CustomerOrder.fromApiRow(Map<String, dynamic>.from(e));
          final cached = prevById[parsed.id];
          if (cached == null) {
            out.add(parsed);
            continue;
          }

          final parsedHasLines =
              parsed.orderLines != null && parsed.orderLines!.isNotEmpty;
          final parsedHasWeight = (parsed.weightGrams ?? 0) > 0.0001;
          final parsedLooksDefaultGold = !parsedHasLines &&
              !parsedHasWeight &&
              (parsed.oldGoldWeight ?? 0) <= 0.0001 &&
              (parsed.oldGoldAmount ?? 0) <= 0.0001 &&
              (parsed.oldSilverWeight ?? 0) <= 0.0001 &&
              (parsed.oldSilverAmount ?? 0) <= 0.0001 &&
              parsed.metalType == 'gold';
          final cachedHasRichDetails =
              (cached.orderLines != null && cached.orderLines!.isNotEmpty) ||
                  (cached.weightGrams ?? 0) > 0.0001 ||
                  cached.metalType != 'gold';

          final merged = CustomerOrder(
            id: parsed.id,
            customerId: parsed.customerId ?? cached.customerId,
            customerName: parsed.customerName,
            customerPhone: parsed.customerPhone,
            productType: (parsed.productType.trim().isNotEmpty &&
                    parsed.productType != 'other')
                ? parsed.productType
                : cached.productType,
            metalType: (parsedLooksDefaultGold && cachedHasRichDetails)
                ? cached.metalType
                : parsed.metalType,
            customProductName:
                (parsed.customProductName ?? '').trim().isNotEmpty &&
                        parsed.customProductName != 'Order'
                    ? parsed.customProductName
                    : cached.customProductName,
            billNo: parsed.billNo ?? cached.billNo,
            note: parsed.note ?? cached.note,
            date: parsed.date,
            weightGrams:
                parsedHasWeight ? parsed.weightGrams : cached.weightGrams,
            totalAmount: parsed.totalAmount,
            paidAmount: parsed.paidAmount,
            orderLines: parsedHasLines ? parsed.orderLines : cached.orderLines,
            advanceCashAmount: parsed.advanceCashAmount,
            advanceOnlineAmount: parsed.advanceOnlineAmount,
            oldGoldWeight: parsed.oldGoldWeight ?? cached.oldGoldWeight,
            oldGoldAmount: parsed.oldGoldAmount ?? cached.oldGoldAmount,
            oldSilverWeight: parsed.oldSilverWeight ?? cached.oldSilverWeight,
            oldSilverAmount: parsed.oldSilverAmount ?? cached.oldSilverAmount,
            status: parsed.status,
            createdAt: parsed.createdAt,
            updatedAt: parsed.updatedAt,
          );
          out.add(merged);
        }
      }
      _orders = out;
      await _storage.saveOrders(_orders);
    } catch (_) {
      // keep existing _orders on failure
    }
    notifyListeners();
  }

  /// GET /api/chit — replaces in-memory chit list when successful.
  Future<void> fetchChits() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.chitBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      data ??= body['chits'] ?? body['rows'] ?? body['items'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = _extractChitList(data, body);
      final prevById = <String, ChitEntry>{
        for (final c in _chitEntries) c.id: c,
      };
      final out = <ChitEntry>[];
      for (final e in list) {
        if (e is Map) {
          final parsed = ChitEntry.fromApiRow(Map<String, dynamic>.from(e));
          if (parsed.id.isEmpty) continue;
          out.add(
              ChitEntry.mergeListFetchWithCache(parsed, prevById[parsed.id]));
        }
      }

      // Ensure report/customer screens get real paid values from DB-backed
      // detail endpoint when list payload omits payment totals.
      for (var i = 0; i < out.length; i++) {
        final c = out[i];
        if (c.paidAmount > 1e-6) continue;
        final detailed = await _fetchSingleChit(c.id);
        if (detailed != null && detailed.paidAmount > 1e-6) {
          out[i] = detailed;
        }
      }

      _chitEntries = out;
      await _storage.saveChitEntries(_chitEntries);
    } catch (_) {
      // keep existing on failure
    }
    notifyListeners();
  }

  /// GET /api/old-balance — replaces in-memory list when successful.
  Future<void> fetchOldBalances() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.oldBalanceBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = _extractOldBalanceList(data, body);
      final prevById = <String, OldBalanceEntry>{
        for (final c in _oldBalanceEntries) c.id: c,
      };
      final out = <OldBalanceEntry>[];
      for (final e in list) {
        if (e is Map) {
          final map = Map<String, dynamic>.from(e);
          if ((map['status'] ?? '').toString() == 'deleted') continue;
          final parsed = OldBalanceEntry.fromApiRow(map);
          if (parsed.id.isEmpty) continue;
          out.add(OldBalanceEntry.mergeListFetchWithCache(
              parsed, prevById[parsed.id]));
        }
      }
      _oldBalanceEntries = out;
      await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    } catch (_) {
      // keep existing on failure
    }
    notifyListeners();
  }

  /// GET /api/chit/:id and merge into [chitEntries] (full payment history).
  Future<void> refreshChitFromServer(String chitId) async {
    final tid = chitId.trim();
    if (tid.isEmpty) return;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    final detailed = await _fetchSingleChit(tid);
    if (detailed == null) return;
    final i = _chitEntries.indexWhere((c) => c.id == tid);
    if (i >= 0) {
      _chitEntries[i] = detailed;
    } else {
      _chitEntries.insert(0, detailed);
    }
    await _storage.saveChitEntries(_chitEntries);
    notifyListeners();
  }

  /// GET /api/orders/:id — unwraps common `data` / `data.order` shapes.
  Future<CustomerOrder?> _fetchSingleOrder(String orderId) async {
    final tid = orderId.trim();
    if (tid.isEmpty) return null;
    try {
      final res = await http.get(
        _apiUri('${AppConfig.ordersBasePath}/${Uri.encodeComponent(tid)}'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      Map<String, dynamic>? row;
      Map<String, dynamic> mergeOrderWithSiblings(
        Map<String, dynamic> baseOrder,
        Map<String, dynamic> container,
      ) {
        final merged = Map<String, dynamic>.from(baseOrder);
        for (final key in <String>[
          'products',
          'order_products',
          'orderProducts',
          'items',
          'order_items',
          'orderItems',
          'weight_grams',
          'weightGrams',
          'total_weight',
          'totalWeight',
          'total_grams',
          'totalGrams',
          'gram',
          'grams',
        ]) {
          final v = container[key];
          if (v == null) continue;
          final current = merged[key];
          final isCurrentEmpty = current == null ||
              (current is String && current.trim().isEmpty) ||
              (current is List && current.isEmpty);
          if (isCurrentEmpty) {
            merged[key] = v;
          }
        }
        return merged;
      }

      if (data is Map) {
        final outer = Map<String, dynamic>.from(data);
        Map<String, dynamic> working = outer;
        final inner = outer['order'];
        if (inner is Map) {
          working = mergeOrderWithSiblings(
            Map<String, dynamic>.from(inner),
            outer,
          );
        }
        void mergeCustomer(
            Map<String, dynamic> target, Map<String, dynamic> c) {
          final nameKeys = [
            'customer_name',
            'customerName',
            'name',
            'full_name',
            'fullName',
          ];
          final phoneKeys = [
            'phone_number',
            'phoneNumber',
            'phone',
            'mobile',
          ];
          final idKeys = ['customer_id', 'customerId', 'id', 'cust_id'];
          var hasName = false;
          for (final k in nameKeys) {
            if ((target[k]?.toString().trim() ?? '').isNotEmpty) {
              hasName = true;
              break;
            }
          }
          if (!hasName) {
            for (final k in nameKeys) {
              final v = c[k];
              if (v != null && v.toString().trim().isNotEmpty) {
                target['customer_name'] = v.toString().trim();
                break;
              }
            }
          }
          var hasPhone = false;
          for (final k in phoneKeys) {
            if ((target[k]?.toString().trim() ?? '').isNotEmpty) {
              hasPhone = true;
              break;
            }
          }
          if (!hasPhone) {
            for (final k in phoneKeys) {
              final v = c[k];
              if (v != null && v.toString().trim().isNotEmpty) {
                target['phone_number'] = v.toString().trim();
                break;
              }
            }
          }
          final hasCustomerId = idKeys
              .any((k) => (target[k]?.toString().trim() ?? '').isNotEmpty);
          if (!hasCustomerId) {
            for (final k in idKeys) {
              final v = c[k];
              if (v != null && v.toString().trim().isNotEmpty) {
                target['customer_id'] = v.toString().trim();
                break;
              }
            }
          }
        }

        final cust = outer['customer'];
        if (cust is Map) {
          mergeCustomer(working, Map<String, dynamic>.from(cust));
        }
        final rowCust = working['customer'];
        if (rowCust is Map) {
          mergeCustomer(working, Map<String, dynamic>.from(rowCust));
        }
        row = working;
      } else if (data is List && data.isNotEmpty && data.first is Map) {
        final first = Map<String, dynamic>.from(data.first as Map);
        final inner = first['order'];
        if (inner is Map) {
          row = mergeOrderWithSiblings(
            Map<String, dynamic>.from(inner),
            first,
          );
        } else {
          row = first;
        }
      }
      if (row == null || row.isEmpty) {
        final topOrder = body['order'];
        if (topOrder is Map) {
          row = mergeOrderWithSiblings(
            Map<String, dynamic>.from(topOrder),
            body,
          );
        }
      }
      if (row == null || row.isEmpty) return null;
      return CustomerOrder.fromApiRow(row);
    } catch (_) {
      return null;
    }
  }

  Future<CustomerOrder?> getOrderForEdit(String orderId) async {
    final localIndex = _orders.indexWhere((o) => o.id == orderId);
    final CustomerOrder? local = localIndex == -1 ? null : _orders[localIndex];
    final fresh = await _fetchSingleOrder(orderId);
    if (fresh == null) return local;
    if (local == null) return fresh;
    return CustomerOrder(
      id: fresh.id,
      customerId: fresh.customerId ?? local.customerId,
      customerName: fresh.customerName,
      customerPhone: fresh.customerPhone,
      productType:
          (fresh.productType.trim().isNotEmpty && fresh.productType != 'other')
              ? fresh.productType
              : local.productType,
      metalType:
          fresh.metalType.trim().isNotEmpty ? fresh.metalType : local.metalType,
      customProductName: fresh.customProductName ?? local.customProductName,
      billNo: fresh.billNo ?? local.billNo,
      note: fresh.note ?? local.note,
      date: fresh.date,
      weightGrams: fresh.weightGrams ?? local.weightGrams,
      totalAmount: fresh.totalAmount,
      paidAmount: fresh.paidAmount,
      orderLines: fresh.orderLines ?? local.orderLines,
      advanceCashAmount: fresh.advanceCashAmount,
      advanceOnlineAmount: fresh.advanceOnlineAmount,
      oldGoldWeight: fresh.oldGoldWeight ?? local.oldGoldWeight,
      oldGoldAmount: fresh.oldGoldAmount ?? local.oldGoldAmount,
      oldSilverWeight: fresh.oldSilverWeight ?? local.oldSilverWeight,
      oldSilverAmount: fresh.oldSilverAmount ?? local.oldSilverAmount,
      status: fresh.status,
      createdAt: fresh.createdAt,
      updatedAt: fresh.updatedAt,
    );
  }

  Future<ChitEntry?> _fetchSingleChit(String chitId) async {
    final tid = chitId.trim();
    if (tid.isEmpty) return null;
    try {
      final res = await http.get(
        _apiUri('${AppConfig.chitBasePath}/${Uri.encodeComponent(tid)}'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      Map<String, dynamic>? row;
      if (data is Map) {
        row = Map<String, dynamic>.from(data);
        final inner = row['chit'];
        if (inner is Map) {
          row = Map<String, dynamic>.from(inner);
        }
      } else if (data is List && data.isNotEmpty && data.first is Map) {
        row = Map<String, dynamic>.from(data.first as Map);
      }
      if (row == null || row.isEmpty) {
        final top = body['chit'];
        if (top is Map) row = Map<String, dynamic>.from(top);
      }
      if (row == null || row.isEmpty) {
        if (body['customer_name'] != null ||
            body['customerName'] != null ||
            body['phone_number'] != null ||
            body['phoneNumber'] != null ||
            body['chit_id'] != null) {
          row = Map<String, dynamic>.from(body);
        }
      }
      if (row == null || row.isEmpty) return null;
      return ChitEntry.fromApiRow(row);
    } catch (_) {
      return null;
    }
  }

  Future<void> refreshOldBalanceFromServer(String oldBalanceId) async {
    final tid = oldBalanceId.trim();
    if (tid.isEmpty) return;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    final detailed = await _fetchSingleOldBalance(tid);
    if (detailed == null) return;
    final i = _oldBalanceEntries.indexWhere((c) => c.id == tid);
    if (i >= 0) {
      _oldBalanceEntries[i] = detailed;
    } else {
      _oldBalanceEntries.insert(0, detailed);
    }
    await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    notifyListeners();
  }

  Future<OldBalanceEntry?> _fetchSingleOldBalance(String id) async {
    final tid = id.trim();
    if (tid.isEmpty) return null;
    try {
      final res = await http.get(
        _apiUri('${AppConfig.oldBalanceBasePath}/${Uri.encodeComponent(tid)}'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      Map<String, dynamic>? row;
      if (data is Map) {
        row = Map<String, dynamic>.from(data);
        final inner = row['oldBalance'] ?? row['old_balance'];
        if (inner is Map) {
          row = Map<String, dynamic>.from(inner);
        }
      }
      if (row == null || row.isEmpty) {
        final top = body['oldBalance'] ?? body['old_balance'];
        if (top is Map) row = Map<String, dynamic>.from(top);
      }
      if (row == null || row.isEmpty) {
        if (body['customer_name'] != null ||
            body['customerName'] != null ||
            body['total_amount'] != null ||
            body['totalAmount'] != null) {
          row = Map<String, dynamic>.from(body);
        }
      }
      if (row == null || row.isEmpty) return null;
      return OldBalanceEntry.fromApiRow(row);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _chitPaymentJsonBody({
    required String chitId,
    required double paymentAmount,
    required String paymentType,
    required double cashAmount,
    required double onlineAmount,
    required String customerName,
    required String phoneNumber,
  }) {
    final name = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final phone = phoneNumber.trim();
    final amt = paymentAmount;
    return {
      'paymentAmount': amt,
      'paymentType': paymentType,
      'payment_amount': amt,
      'payment_type': paymentType,
      'amount': amt,
      'cashAmount': cashAmount,
      'cash_amount': cashAmount,
      'onlineAmount': onlineAmount,
      'online_amount': onlineAmount,
      'chitId': chitId,
      'chit_id': chitId,
      'customerName': name,
      'phoneNumber': phone,
      'customer_name': name,
      'phone_number': phone,
      'name': name,
      'phone': phone,
      'customer': {
        'name': name,
        'phone': phone,
        'customerName': name,
        'customer_name': name,
        'phoneNumber': phone,
        'phone_number': phone,
      },
    };
  }

  Uri _chitPaymentUriWithQuery(
    String chitId,
    String customerName,
    String phoneNumber,
    double paymentAmount,
    String paymentType,
  ) {
    final name = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final ph = phoneNumber.trim();
    final base = _apiUri(
      '${AppConfig.chitBasePath}/${Uri.encodeComponent(chitId.trim())}/payment',
    );
    return base.replace(
      queryParameters: {
        ...base.queryParameters,
        'customer_name': name,
        'customerName': name,
        'phone_number': ph,
        'phoneNumber': ph,
        'payment_amount': paymentAmount.toString(),
        'paymentAmount': paymentAmount.toString(),
        'payment_type': paymentType,
        'paymentType': paymentType,
      },
    );
  }

  Map<String, dynamic> _oldBalancePaymentJsonBody({
    required String oldBalanceId,
    required double paymentAmount,
    required String paymentType,
    required double cashAmount,
    required double onlineAmount,
    required String customerName,
    required String phoneNumber,
  }) {
    final name = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final phone = phoneNumber.trim();
    final amt = paymentAmount;
    return {
      'paymentAmount': amt,
      'paymentType': paymentType,
      'payment_amount': amt,
      'payment_type': paymentType,
      'amount': amt,
      'cashAmount': cashAmount,
      'cash_amount': cashAmount,
      'onlineAmount': onlineAmount,
      'online_amount': onlineAmount,
      'oldBalanceId': oldBalanceId,
      'old_balance_id': oldBalanceId,
      'customerName': name,
      'phoneNumber': phone,
      'customer_name': name,
      'phone_number': phone,
      'name': name,
      'phone': phone,
      'customer': {
        'name': name,
        'phone': phone,
        'customerName': name,
        'customer_name': name,
        'phoneNumber': phone,
        'phone_number': phone,
      },
    };
  }

  Uri _oldBalancePaymentUriWithQuery(
    String oldBalanceId,
    String customerName,
    String phoneNumber,
    double paymentAmount,
    String paymentType,
  ) {
    final name = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
    final ph = phoneNumber.trim();
    final base = _apiUri(
      '${AppConfig.oldBalanceBasePath}/${Uri.encodeComponent(oldBalanceId.trim())}/payment',
    );
    return base.replace(
      queryParameters: {
        ...base.queryParameters,
        'customer_name': name,
        'customerName': name,
        'phone_number': ph,
        'phoneNumber': ph,
        'payment_amount': paymentAmount.toString(),
        'paymentAmount': paymentAmount.toString(),
        'payment_type': paymentType,
        'paymentType': paymentType,
      },
    );
  }

  /// Loads product types for Sales screen (GET /api/product-types).
  Future<void> fetchProductTypes() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _apiProductTypes = [];
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.productTypesPath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _apiProductTypes = [];
        notifyListeners();
        return;
      }
      final list = _extractProductTypesJsonList(res.body, body);
      final parsed = <ApiProductType>[];
      for (final e in list) {
        if (e is Map) {
          final t = ApiProductType.fromJson(Map<String, dynamic>.from(e));
          if (t.id.isNotEmpty) parsed.add(t);
        }
      }
      _apiProductTypes = parsed;
    } catch (_) {
      _apiProductTypes = [];
    }
    notifyListeners();
  }

  /// POST /api/product-types. Returns null on success.
  Future<String?> createProductType({
    required String name,
    String emoji = '📦',
  }) async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return 'Not signed in';
    final n = name.trim();
    if (n.isEmpty) return 'Name is required';
    final em = emoji.trim().isEmpty ? '📦' : emoji.trim();
    final productType = ApiProductType.encodeProductTypeField(n, em);
    try {
      final res = await http.post(
        _apiUri(AppConfig.productTypesPath),
        headers: {
          ...await _authHeaders(),
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'product_type': productType}),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final created = _parseProductTypeFromEnvelope(body);
        await fetchProductTypes();
        if (created != null &&
            !_apiProductTypes.any((e) => e.id == created.id)) {
          _apiProductTypes = [..._apiProductTypes, created];
          notifyListeners();
        }
        return null;
      }
      if (res.statusCode == 401) return 'Session expired — sign in again';
      if (res.statusCode == 403) return 'You do not have permission';
      return _apiErrorMessage(body);
    } catch (e) {
      return _friendlyNetworkError(e);
    }
  }

  /// PUT /api/product-types/:id. Returns null on success.
  Future<String?> updateProductType(
    String id, {
    required String name,
    String emoji = '📦',
  }) async {
    final tid = id.trim();
    if (tid.isEmpty) return 'Invalid id';
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return 'Not signed in';
    final n = name.trim();
    if (n.isEmpty) return 'Name is required';
    final em = emoji.trim().isEmpty ? '📦' : emoji.trim();
    final productType = ApiProductType.encodeProductTypeField(n, em);
    try {
      final path = '${AppConfig.productTypesPath}/${Uri.encodeComponent(tid)}';
      final res = await http.put(
        _apiUri(path),
        headers: {
          ...await _authHeaders(),
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'product_type': productType}),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final updated = _parseProductTypeFromEnvelope(body);
        await fetchProductTypes();
        if (updated != null) {
          final idx = _apiProductTypes.indexWhere((e) => e.id == updated.id);
          if (idx >= 0) {
            final next = List<ApiProductType>.from(_apiProductTypes);
            next[idx] = updated;
            _apiProductTypes = next;
            notifyListeners();
          } else if (!_apiProductTypes.any((e) => e.id == updated.id)) {
            _apiProductTypes = [..._apiProductTypes, updated];
            notifyListeners();
          }
        }
        return null;
      }
      if (res.statusCode == 401) return 'Session expired — sign in again';
      if (res.statusCode == 403) return 'You do not have permission';
      return _apiErrorMessage(body);
    } catch (e) {
      return _friendlyNetworkError(e);
    }
  }

  /// DELETE /api/product-types/:id (super_admin on server). Returns null on success.
  Future<String?> deleteProductType(String id) async {
    final tid = id.trim();
    if (tid.isEmpty) return 'Invalid id';
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return 'Not signed in';
    try {
      final path = '${AppConfig.productTypesPath}/${Uri.encodeComponent(tid)}';
      final res = await http.delete(
        _apiUri(path),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await fetchProductTypes();
        return null;
      }
      if (res.statusCode == 401) return 'Session expired — sign in again';
      if (res.statusCode == 403) {
        return 'You do not have permission (delete may require super admin)';
      }
      return _apiErrorMessage(body);
    } catch (e) {
      return _friendlyNetworkError(e);
    }
  }

  Future<void> setCashBalanceTarget(double target) async {
    _cashBalanceAdjustment = target - _txnCashNet;
    await _storage.saveCashBalanceAdjustment(_cashBalanceAdjustment);
    notifyListeners();
  }

  Future<void> setOnlineBalanceTarget(double target) async {
    _onlineBalanceAdjustment = target - _txnOnlineNet;
    await _storage.saveOnlineBalanceAdjustment(_onlineBalanceAdjustment);
    notifyListeners();
  }

  Future<void> setSpotPrices({
    required double goldPerGram,
    required double silverPerGram,
    bool recordHistory = true,
  }) async {
    _goldSpotPricePerGram = goldPerGram < 0 ? 0 : goldPerGram;
    _silverSpotPricePerGram = silverPerGram < 0 ? 0 : silverPerGram;
    await _storage.saveGoldSpotPricePerGram(_goldSpotPricePerGram);
    await _storage.saveSilverSpotPricePerGram(_silverSpotPricePerGram);

    if (recordHistory) {
      final now = DateTime.now();
      _spotRateHistory = [
        ..._spotRateHistory,
        {
          'at': now.toIso8601String(),
          'gold': _goldSpotPricePerGram,
          'silver': _silverSpotPricePerGram,
        },
      ];
      if (_spotRateHistory.length > 500) {
        _spotRateHistory =
            _spotRateHistory.sublist(_spotRateHistory.length - 500);
      }
      await _storage.saveSpotRateHistory(_spotRateHistory);
    }
    notifyListeners();
  }

  double _metalRateDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().replaceAll(',', '')) ?? 0;
  }

  /// GET /api/metal-rates/current — latest gold & silver ₹/g from server.
  Future<void> fetchCurrentMetalRatesFromApi() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    try {
      final res = await http.get(
        _apiUri('${AppConfig.metalRatesBasePath}/current'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return;

      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      if (data is! List) return;

      var gold = _goldSpotPricePerGram;
      var silver = _silverSpotPricePerGram;
      for (final e in data) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        final type =
            (m['metal_type'] ?? m['metalType'] ?? '').toString().toLowerCase();
        final rate = _metalRateDouble(m['rate_per_gram'] ?? m['ratePerGram']);
        if (type == 'gold' && rate > 0) gold = rate;
        if (type == 'silver' && rate > 0) silver = rate;
      }

      await setSpotPrices(
        goldPerGram: gold,
        silverPerGram: silver,
        recordHistory: false,
      );
    } catch (_) {
      // keep cached spot prices
    }
  }

  /// GET /api/balance — set local cash/online display to match server store_balance.
  Future<void> syncStoreBalanceFromApi() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    try {
      final res = await http.get(
        _apiUri(AppConfig.balanceBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return;

      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      if (data is! Map) return;
      final m = Map<String, dynamic>.from(data);
      final cash = _metalRateDouble(m['cash_amount'] ?? m['cashAmount']);
      final online = _metalRateDouble(m['online_amount'] ?? m['onlineAmount']);
      await setCashBalanceTarget(cash);
      await setOnlineBalanceTarget(online);
    } catch (_) {}
    notifyListeners();
  }

  /// Persist dashboard cash/online targets to API.
  ///
  /// Some deployments implement `/balance/add` as "set absolute totals", while
  /// others implement true add/reduce semantics. We handle both by:
  /// 1) trying absolute set via `/balance/add`,
  /// 2) verifying server values,
  /// 3) applying add/reduce delta correction if needed.
  Future<String?> syncStoreBalanceToApi({
    required double cashAmount,
    required double onlineAmount,
  }) async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return _lastApiError;
    }
    final c = cashAmount < 0 ? 0.0 : cashAmount;
    final o = onlineAmount < 0 ? 0.0 : onlineAmount;
    try {
      bool _closeEnough(double a, double b) => (a - b).abs() <= 0.009;

      Future<String?> _postBalance(
          String suffix, double cash, double online) async {
        final res = await http.post(
          _apiUri('${AppConfig.balanceBasePath}/$suffix'),
          headers: await _authHeaders(),
          body: jsonEncode({
            'cashAmount': cash,
            'onlineAmount': online,
            'cash_amount': cash,
            'online_amount': online,
          }),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        return null;
      }

      Future<(double, double)?> _serverBalance() async {
        final res = await http.get(
          _apiUri(AppConfig.balanceBasePath),
          headers: await _authHeaders(),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) return null;
        dynamic data = body['data'];
        if (data is String) {
          try {
            data = jsonDecode(data);
          } catch (_) {}
        }
        if (data is! Map) return null;
        final m = Map<String, dynamic>.from(data);
        final rc = _metalRateDouble(m['cash_amount'] ?? m['cashAmount']);
        final ro = _metalRateDouble(m['online_amount'] ?? m['onlineAmount']);
        return (rc, ro);
      }

      // Strategy A: treat `/add` as "set absolute totals".
      final setErr = await _postBalance('add', c, o);
      if (setErr != null) {
        _lastApiError = setErr;
        return _lastApiError;
      }

      var server = await _serverBalance();
      if (server == null) {
        // If read-back is unavailable, keep local target and return success.
        await setCashBalanceTarget(c);
        await setOnlineBalanceTarget(o);
        return null;
      }

      var currentCash = server.$1;
      var currentOnline = server.$2;
      final needsCorrection =
          !_closeEnough(currentCash, c) || !_closeEnough(currentOnline, o);

      // Strategy B: if needed, correct using add/reduce deltas.
      if (needsCorrection) {
        final cashDiff = c - currentCash;
        final onlineDiff = o - currentOnline;

        if (cashDiff > 0 || onlineDiff > 0) {
          final addErr = await _postBalance(
            'add',
            cashDiff > 0 ? cashDiff : 0,
            onlineDiff > 0 ? onlineDiff : 0,
          );
          if (addErr != null) {
            _lastApiError = addErr;
            return _lastApiError;
          }
        }

        if (cashDiff < 0 || onlineDiff < 0) {
          final reduceErr = await _postBalance(
            'reduce',
            cashDiff < 0 ? cashDiff.abs() : 0,
            onlineDiff < 0 ? onlineDiff.abs() : 0,
          );
          if (reduceErr != null) {
            _lastApiError = reduceErr;
            return _lastApiError;
          }
        }

        server = await _serverBalance();
        if (server != null) {
          currentCash = server.$1;
          currentOnline = server.$2;
        }
      }

      await setCashBalanceTarget(currentCash);
      await setOnlineBalanceTarget(currentOnline);

      if (!_closeEnough(currentCash, c) || !_closeEnough(currentOnline, o)) {
        _lastApiError = 'Server balance did not match requested values';
        return _lastApiError;
      }
      return null;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return _lastApiError;
    }
  }

  Future<String?> transferBetweenStoreBalances({
    required String from,
    required String to,
    required double amount,
    String note = '',
  }) async {
    _lastApiError = null;
    final fromSide = from.trim().toLowerCase();
    final toSide = to.trim().toLowerCase();
    if ((fromSide != 'cash' && fromSide != 'online') ||
        (toSide != 'cash' && toSide != 'online')) {
      return 'Invalid transfer source';
    }
    if (fromSide == toSide) return 'Transfer from and to cannot be same';
    if (amount <= 0) return 'Enter valid amount';
    if (fromSide == 'cash' && amount > cashBalance) {
      return 'Transfer amount exceeds cash balance';
    }
    if (fromSide == 'online' && amount > onlineBalance) {
      return 'Transfer amount exceeds online balance';
    }
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return _lastApiError;
    }
    try {
      final nowIso = DateTime.now().toIso8601String();
      final res = await http.post(
        _apiUri('${AppConfig.balanceBasePath}/transfer'),
        headers: await _authHeaders(),
        body: jsonEncode({
          'transferFrom': fromSide,
          'transferTo': toSide,
          'transferAmount': amount,
          'transferDate': nowIso,
          if (note.trim().isNotEmpty) 'description': note.trim(),
        }),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(body);
        return _lastApiError;
      }
      await syncStoreBalanceFromApi();
      await fetchSelfBalanceTransferHistory();
      return null;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return _lastApiError;
    }
  }

  List<Map<String, dynamic>> _extractTransferHistory(dynamic payload) {
    if (payload is List) {
      return payload
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (payload is Map) {
      for (final k in ['rows', 'items', 'history', 'transfers', 'data']) {
        final v = payload[k];
        if (v is List) {
          return v
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
      return [Map<String, dynamic>.from(payload)];
    }
    return [];
  }

  Future<void> fetchSelfBalanceTransferHistory() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    try {
      final res = await http.get(
        _apiUri('${AppConfig.balanceBasePath}/transfer/history'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) return;
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = _extractTransferHistory(data);
      list.sort((a, b) {
        final da = transferMapDate(a) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final db = transferMapDate(b) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
      _selfBalanceTransfers = list;
      await _storage.saveSelfBalanceTransfers(_selfBalanceTransfers);
      notifyListeners();
    } catch (_) {
      // keep cached transfer history
    }
  }

  double _transferAmount(Map<String, dynamic> m) {
    final a = _metalRateDouble(m['amount']);
    if (a > 0) return a;
    final b = _metalRateDouble(m['transfer_amount']);
    if (b > 0) return b;
    return _metalRateDouble(m['transferAmount']);
  }

  String _transferFromSide(Map<String, dynamic> m) {
    final s = (m['from'] ?? m['transfer_from'] ?? m['transferFrom'] ?? 'cash')
        .toString()
        .trim()
        .toLowerCase();
    return s == 'online' ? 'online' : 'cash';
  }

  String _transferToSide(Map<String, dynamic> m) {
    final s = (m['to'] ?? m['transfer_to'] ?? m['transferTo'] ?? 'online')
        .toString()
        .trim()
        .toLowerCase();
    return s == 'cash' ? 'cash' : 'online';
  }

  String _transferIdentity(Map<String, dynamic> m) {
    final idNum = _transferApiId(m);
    final id = idNum?.toString() ??
        (m['id'] ?? m['transfer_id'] ?? m['transferId'] ?? '')
            .toString()
            .trim();
    if (id.isNotEmpty) return 'id:$id';
    final at = (m['createdAt'] ??
            m['created_at'] ??
            m['transfer_date'] ??
            m['transferDate'] ??
            '')
        .toString()
        .trim();
    final from = _transferFromSide(m);
    final to = _transferToSide(m);
    final amount = _transferAmount(m);
    return '$at|$from|$to|$amount';
  }

  int? _transferApiId(Map<String, dynamic> m) {
    final raw = m['id'] ??
        m['transfer_id'] ??
        m['transferId'] ??
        m['balance_transfer_id'] ??
        m['balanceTransferId'];
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    return int.tryParse(s);
  }

  Future<String?> deleteSelfBalanceTransfer(Map<String, dynamic> transfer) async {
    _lastApiError = null;
    final apiId = _transferApiId(transfer);
    final id = apiId?.toString() ?? '';
    final amount = _transferAmount(transfer);
    final fromSide = _transferFromSide(transfer);
    final toSide = _transferToSide(transfer);
    final ident = _transferIdentity(transfer);

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty && id.isNotEmpty) {
      try {
        final res = await http.delete(
          _apiUri('${AppConfig.balanceBasePath}/transfer/${Uri.encodeComponent(id)}'),
          headers: await _authHeaders(),
        );
        final body = _jsonMap(res.body);
        if ((res.statusCode < 200 || res.statusCode >= 300) &&
            res.statusCode != 404) {
          final err = _apiErrorMessage(body);
          _lastApiError = err;
          return err;
        }
        await syncStoreBalanceFromApi();
        await fetchSelfBalanceTransferHistory();
        return null;
      } catch (e) {
        _lastApiError = _friendlyNetworkError(e);
        return _lastApiError;
      }
    }

    // Local fallback (or rows without server id): remove row and reverse transfer.
    _selfBalanceTransfers = _selfBalanceTransfers
        .where((m) => _transferIdentity(m) != ident)
        .toList();
    await _storage.saveSelfBalanceTransfers(_selfBalanceTransfers);
    if (amount > 0) {
      if (fromSide == 'cash' && toSide == 'online') {
        final nextCash = cashBalance + amount;
        final nextOnline = (onlineBalance - amount) < 0 ? 0.0 : (onlineBalance - amount);
        await setCashBalanceTarget(nextCash);
        await setOnlineBalanceTarget(nextOnline);
      } else if (fromSide == 'online' && toSide == 'cash') {
        final nextOnline = onlineBalance + amount;
        final nextCash = (cashBalance - amount) < 0 ? 0.0 : (cashBalance - amount);
        await setCashBalanceTarget(nextCash);
        await setOnlineBalanceTarget(nextOnline);
      }
    }
    notifyListeners();
    return null;
  }

  /// Local **calendar** date as `yyyy-MM-dd` for `effectiveDate`.
  ///
  /// Do not send UTC midnight (`…T18:30:00.000Z` for IST): MySQL `DATE` rejects it
  /// or stores the wrong day. Backend `isISO8601` accepts plain dates.
  String _metalEffectiveDateIso() {
    final n = DateTime.now();
    final y = n.year.toString().padLeft(4, '0');
    final m = n.month.toString().padLeft(2, '0');
    final d = n.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, dynamic> _metalRatePutBody(
    String metalType,
    double ratePerGram, {
    String? effectiveDateIso,
  }) {
    final mt = metalType.toLowerCase();
    final body = <String, dynamic>{
      'metalType': mt,
      'metal_type': mt,
      'ratePerGram': ratePerGram,
      'rate_per_gram': ratePerGram,
    };
    final ed = effectiveDateIso?.trim();
    if (ed != null && ed.isNotEmpty) {
      body['effectiveDate'] = ed;
      body['effective_date'] = ed;
    }
    return body;
  }

  Future<String?> _putMetalRateByLatestId(
    String metalType,
    double ratePerGram,
    String effectiveIso,
  ) async {
    final get = await http.get(
      _apiUri(
        '${AppConfig.metalRatesBasePath}/latest/${Uri.encodeComponent(metalType)}',
      ),
      headers: await _authHeaders(),
    );
    final getBody = _jsonMap(get.body);
    if (get.statusCode < 200 || get.statusCode >= 300) {
      return _apiErrorMessage(getBody);
    }
    dynamic data = getBody['data'];
    if (data is! Map) return 'Could not load latest $metalType rate';
    final id = int.tryParse('${data['id']}');
    if (id == null) return 'Invalid metal rate id';
    // Rate-only PUT — same as same-day sync; avoids duplicate-date validation on update.
    final put = await http.put(
      _apiUri('${AppConfig.metalRatesBasePath}/$id'),
      headers: await _authHeaders(),
      body: jsonEncode(_metalRatePutBody(metalType, ratePerGram)),
    );
    final putBody = _jsonMap(put.body);
    if (put.statusCode < 200 || put.statusCode >= 300) {
      return _apiErrorMessage(putBody);
    }
    return null;
  }

  /// POST new row or PUT today's row — persists to MySQL (admin / super_admin on server).
  Future<String?> _syncOneMetalRateToServer(
    String metalType,
    double ratePerGram,
    String effectiveIso,
  ) async {
    int? existingId;
    var sameCalendarDay = false;
    final get = await http.get(
      _apiUri(
        '${AppConfig.metalRatesBasePath}/latest/${Uri.encodeComponent(metalType)}',
      ),
      headers: await _authHeaders(),
    );
    if (get.statusCode >= 200 && get.statusCode < 300) {
      final body = _jsonMap(get.body);
      final data = body['data'];
      if (data is Map) {
        existingId = int.tryParse('${data['id']}');
        final ed = data['effective_date'] ?? data['effectiveDate'];
        final parsed = ed != null ? DateTime.tryParse(ed.toString()) : null;
        if (parsed != null) {
          final loc = parsed.toLocal();
          final now = DateTime.now();
          sameCalendarDay = loc.year == now.year &&
              loc.month == now.month &&
              loc.day == now.day;
        }
      }
    }

    if (existingId != null && sameCalendarDay) {
      // Updating today’s row again (possibly many times per day). Omit effective date so
      // the server does not re-apply “metal + date must be unique” like a new insert.
      final put = await http.put(
        _apiUri('${AppConfig.metalRatesBasePath}/$existingId'),
        headers: await _authHeaders(),
        body: jsonEncode(_metalRatePutBody(metalType, ratePerGram)),
      );
      final pb = _jsonMap(put.body);
      if (put.statusCode < 200 || put.statusCode >= 300) {
        return _apiErrorMessage(pb);
      }
      return null;
    }

    final mt = metalType.toLowerCase();
    final post = await http.post(
      _apiUri(AppConfig.metalRatesBasePath),
      headers: await _authHeaders(),
      body: jsonEncode({
        'metalType': mt,
        'metal_type': mt,
        'ratePerGram': ratePerGram,
        'rate_per_gram': ratePerGram,
        'effectiveDate': effectiveIso,
        'effective_date': effectiveIso,
      }),
    );
    final postBody = _jsonMap(post.body);
    if (post.statusCode >= 200 && post.statusCode < 300) return null;
    if (post.statusCode == 409) {
      return _putMetalRateByLatestId(metalType, ratePerGram, effectiveIso);
    }
    return _apiErrorMessage(postBody);
  }

  /// Saves gold/silver ₹/g to the API DB ([POST] / [PUT] /api/metal-rates). Requires admin on server.
  Future<String?> syncMetalRatesToServer({
    required double goldPerGram,
    required double silverPerGram,
  }) async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return _lastApiError;
    }
    if (goldPerGram < 0.01 && silverPerGram < 0.01) {
      return null;
    }
    final effectiveIso = _metalEffectiveDateIso();
    try {
      if (goldPerGram >= 0.01) {
        final e =
            await _syncOneMetalRateToServer('gold', goldPerGram, effectiveIso);
        if (e != null) {
          _lastApiError = e;
          return e;
        }
      }
      if (silverPerGram >= 0.01) {
        final e = await _syncOneMetalRateToServer(
            'silver', silverPerGram, effectiveIso);
        if (e != null) {
          _lastApiError = e;
          return e;
        }
      }
      return null;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return _lastApiError;
    }
  }

  List<dynamic> _extractMetalRatesList(dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'metalRates',
        'rates',
        'rows',
        'items',
        'list',
        'records',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>['metalRates', 'rates', 'rows', 'items']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  Map<String, dynamic>? _normalizeMetalRateRow(Map<dynamic, dynamic> raw) {
    final id = int.tryParse('${raw['id']}');
    if (id == null) return null;
    final mt =
        (raw['metal_type'] ?? raw['metalType'] ?? '').toString().toLowerCase();
    if (mt != 'gold' && mt != 'silver') return null;
    final rate = _metalRateDouble(raw['rate_per_gram'] ?? raw['ratePerGram']);

    // When the rate was updated (for UI — avoids showing 12:00 AM from DATE-only effective).
    final displayAt = parseFlexibleApiDate(raw['updated_at'] ?? raw['updatedAt']) ??
        parseFlexibleApiDate(raw['modified_at'] ?? raw['modifiedAt']) ??
        parseFlexibleApiDate(raw['created_at'] ?? raw['createdAt']) ??
        parseFlexibleApiDate(raw['at']);

    // Effective calendar day for filters/edits — MySQL DATE parses as midnight; do not use for time label.
    final edRaw = raw['effective_date'] ?? raw['effectiveDate'];
    String? effectiveDateYmd;
    if (edRaw != null) {
      final s = edRaw.toString().trim();
      if (s.length >= 10) {
        final head = s.substring(0, 10);
        if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(head)) {
          effectiveDateYmd = head;
        }
      }
    }
    DateTime? effectiveAt =
        edRaw != null ? DateTime.tryParse(edRaw.toString()) : null;
    if (effectiveAt == null) {
      effectiveAt = displayAt;
    }
    return <String, dynamic>{
      'id': id,
      'metalType': mt,
      'ratePerGram': rate,
      'effectiveAt': effectiveAt,
      if (displayAt != null) 'displayAt': displayAt,
      if (effectiveDateYmd != null) 'effectiveDateYmd': effectiveDateYmd,
    };
  }

  /// GET /api/metal-rates — list rows for admin (edit/delete in Reports → Rates).
  Future<void> fetchMetalRatesFromApi() async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _metalRatesApiRows = [];
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.metalRatesBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(body);
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = _extractMetalRatesList(data, body);
      final out = <Map<String, dynamic>>[];
      for (final e in list) {
        if (e is! Map) continue;
        final n = _normalizeMetalRateRow(Map<dynamic, dynamic>.from(e));
        if (n != null) out.add(n);
      }
      DateTime? sortKey(Map<String, dynamic> m) =>
          (m['displayAt'] ?? m['effectiveAt']) as DateTime?;
      out.sort((a, b) {
        final ta = sortKey(a);
        final tb = sortKey(b);
        if (ta == null && tb == null) return 0;
        if (ta == null) return 1;
        if (tb == null) return -1;
        return tb.compareTo(ta);
      });
      _metalRatesApiRows = out;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
    }
    notifyListeners();
  }

  /// PUT /api/metal-rates/:id (admin / super_admin).
  ///
  /// When [effectiveDateIso] is omitted, the request body does not include effective
  /// date fields (rate-only update). Many backends re-run “unique (metal, date)” when
  /// `effective_date` is present and wrongly treat updates like inserts — omit avoids
  /// “gold rate already exists with this date” on edit.
  ///
  /// Pass [effectiveDateIso] as `yyyy-MM-dd` only when the user **changes** the date.
  Future<String?> updateMetalRateById({
    required int id,
    required String metalType,
    required double ratePerGram,
    String? effectiveDateIso,
  }) async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return _lastApiError;
    }
    try {
      final res = await http.put(
        _apiUri('${AppConfig.metalRatesBasePath}/$id'),
        headers: await _authHeaders(),
        body: jsonEncode(_metalRatePutBody(
          metalType,
          ratePerGram,
          effectiveDateIso: effectiveDateIso,
        )),
      );
      final putBody = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(putBody);
        return _lastApiError;
      }
      await fetchMetalRatesFromApi();
      await fetchCurrentMetalRatesFromApi();
      return null;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return _lastApiError;
    }
  }

  /// DELETE /api/metal-rates/:id (admin / super_admin).
  Future<String?> deleteMetalRateById(int id) async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return _lastApiError;
    }
    try {
      final res = await http.delete(
        _apiUri('${AppConfig.metalRatesBasePath}/$id'),
        headers: await _authHeaders(),
      );
      final delBody = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(delBody);
        return _lastApiError;
      }
      await fetchMetalRatesFromApi();
      await fetchCurrentMetalRatesFromApi();
      return null;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return _lastApiError;
    }
  }

  List<dynamic> _extractSuppliersList(dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'suppliers',
        'rows',
        'items',
        'list',
        'data',
        'records',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>['suppliers', 'rows', 'items']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  /// GET /api/suppliers — raw material parties (admin).
  Future<void> fetchSuppliers() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _suppliers = [];
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.suppliersBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = data is List ? data : _extractSuppliersList(data, body);
      final out = <Supplier>[];
      for (final e in list) {
        if (e is Map) {
          final s = Supplier.fromJson(Map<String, dynamic>.from(e));
          if (s.id > 0 && s.supplierName.isNotEmpty) out.add(s);
        }
      }
      out.sort((a, b) =>
          a.supplierName.toLowerCase().compareTo(b.supplierName.toLowerCase()));
      _suppliers = out;
    } catch (_) {
      // keep previous
    }
    notifyListeners();
  }

  /// POST /api/suppliers. Returns new supplier id, or null on failure.
  /// [phone] may be empty.
  Future<int?> addSupplier({
    required String name,
    required String phone,
  }) async {
    _lastApiError = null;
    final n = name.trim();
    final ph = phone.trim();
    if (n.isEmpty) {
      _lastApiError = 'Supplier name is required';
      return null;
    }
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return null;
    }
    try {
      // Server column is NOT NULL — send "" when the user leaves phone optional blank.
      final res = await http.post(
        _apiUri(AppConfig.suppliersBasePath),
        headers: await _authHeaders(),
        body: jsonEncode({
          'supplier_name': n,
          'supplierName': n,
          'phone_number': ph,
          'phoneNumber': ph,
        }),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(body);
        return null;
      }
      int? newId;
      final data = body['data'];
      if (data is Map) {
        newId = int.tryParse('${data['id']}');
      }
      await fetchSuppliers();
      return newId;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return null;
    }
  }

  /// PUT /api/suppliers/:id
  Future<bool> updateSupplier(
    int id, {
    required String name,
    required String phone,
  }) async {
    _lastApiError = null;
    final n = name.trim();
    final ph = phone.trim();
    if (n.isEmpty) {
      _lastApiError = 'Supplier name is required';
      return false;
    }
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return false;
    }
    try {
      final res = await http.put(
        _apiUri('${AppConfig.suppliersBasePath}/${Uri.encodeComponent('$id')}'),
        headers: await _authHeaders(),
        body: jsonEncode({
          'supplier_name': n,
          'supplierName': n,
          'phone_number': ph,
          'phoneNumber': ph,
        }),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(body);
        return false;
      }
      await fetchSuppliers();
      return true;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return false;
    }
  }

  /// DELETE /api/suppliers/:id (super_admin on server; others may get 403).
  Future<bool> deleteSupplier(int id) async {
    _lastApiError = null;
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _lastApiError = 'Not signed in';
      return false;
    }
    try {
      final res = await http.delete(
        _apiUri('${AppConfig.suppliersBasePath}/${Uri.encodeComponent('$id')}'),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _lastApiError = _apiErrorMessage(body);
        return false;
      }
      await fetchSuppliers();
      return true;
    } catch (e) {
      _lastApiError = _friendlyNetworkError(e);
      return false;
    }
  }

  void _rebuildCategoryList() {
    if (_expenseCategoriesServerSynced) {
      final merged = [..._apiExpenseCategories, ..._customCategories];
      merged
          .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      ExpenseCategory.setAll(merged);
    } else {
      ExpenseCategory.setAll([
        ...ExpenseCategory.builtIn,
        ..._apiExpenseCategories,
        ..._customCategories,
      ]);
    }
  }

  List<dynamic> _extractExpenseList(dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'expenses',
        'rows',
        'items',
        'list',
        'records',
        'results',
        'data',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>['expenses', 'rows', 'items', 'list']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  List<dynamic> _extractExpenseCategoryList(
      dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'categories',
        'expenseCategories',
        'expense_categories',
        'rows',
        'items',
        'list',
        'data',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>[
      'categories',
      'rows',
      'items',
      'result',
      'records',
    ]) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  double _money(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);

  double _repaymentCashPart(Map<String, dynamic> row) {
    final cash = _money(row['cash'] ?? row['cash_amount'] ?? row['cashAmount']);
    if (cash > 0) return cash;
    final type = (row['paymentType'] ?? row['payment_type'] ?? '')
        .toString()
        .toLowerCase();
    if (type == 'cash') {
      final amount = _money(row['amount'] ??
          row['payment_amount'] ??
          row['paymentAmount'] ??
          row['paid_amount'] ??
          row['paidAmount']);
      return amount > 0 ? amount : 0;
    }
    return 0;
  }

  double _repaymentOnlinePart(Map<String, dynamic> row) {
    final online =
        _money(row['online'] ?? row['online_amount'] ?? row['onlineAmount']);
    if (online > 0) return online;
    final type = (row['paymentType'] ?? row['payment_type'] ?? '')
        .toString()
        .toLowerCase();
    if (type == 'online') {
      final amount = _money(row['amount'] ??
          row['payment_amount'] ??
          row['paymentAmount'] ??
          row['paid_amount'] ??
          row['paidAmount']);
      return amount > 0 ? amount : 0;
    }
    return 0;
  }

  Map<String, double> _repaymentSplitTotals(List<Map<String, dynamic>> rows) {
    var cashTotal = 0.0;
    var onlineTotal = 0.0;
    for (final r in rows) {
      cashTotal += _repaymentCashPart(r);
      onlineTotal += _repaymentOnlinePart(r);
    }
    return {'cash': cashTotal, 'online': onlineTotal};
  }

  Future<void> _reduceStoreBalancesForDelete({
    required double cashAmount,
    required double onlineAmount,
  }) async {
    final cash = cashAmount > 0 ? cashAmount : 0.0;
    final online = onlineAmount > 0 ? onlineAmount : 0.0;
    if (cash <= 0 && online <= 0) return;
    final nextCash = (cashBalance - cash) < 0 ? 0.0 : (cashBalance - cash);
    final nextOnline =
        (onlineBalance - online) < 0 ? 0.0 : (onlineBalance - online);
    await setCashBalanceTarget(nextCash);
    await setOnlineBalanceTarget(nextOnline);
    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      await syncStoreBalanceToApi(
          cashAmount: nextCash, onlineAmount: nextOnline);
    }
  }

  List<dynamic> _extractSalesList(dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'sales',
        'rows',
        'items',
        'list',
        'records',
        'results',
        'data',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>['sales', 'rows', 'items', 'list']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  /// GET /api/sales row → local sale txn. Id is `api_sale:<dbId>` for merge/dedup.
  AppTransaction _appTransactionFromSaleApiRow(Map<String, dynamic> row) {
    final sid = row['sale_id'] ?? row['saleId'] ?? row['id'];
    final id = 'api_sale:$sid';
    final overall = _money(
      row['overall_amount'] ?? row['overallAmount'] ?? row['amount'],
    );
    final cashRaw = row['cash_payment'] ??
        row['cashPayment'] ??
        row['cash_amount'] ??
        row['cashAmount'];
    final onlineRaw = row['online_payment'] ??
        row['onlinePayment'] ??
        row['online_amount'] ??
        row['onlineAmount'];
    final remainingRaw = row['remaining_amount'] ??
        row['remainingAmount'] ??
        row['pending_amount'] ??
        row['pendingAmount'];
    final cash = cashRaw == null ? null : _money(cashRaw);
    final online = onlineRaw == null ? null : _money(onlineRaw);
    final remaining = remainingRaw == null ? null : _money(remainingRaw);
    final customer =
        (row['customer_name'] ?? row['customerName'] ?? '').toString().trim();
    final phone =
        (row['phone_number'] ?? row['phoneNumber'] ?? '').toString().trim();
    final notes = (row['notes'] ?? '').toString().trim();
    final billRaw = row['bill_no'] ?? row['billNo'];
    final billNo = billRaw != null ? billRaw.toString().trim() : null;
    final bill = (billNo != null && billNo.isNotEmpty) ? billNo : null;

    final osw = _money(row['old_silver_weight'] ?? row['oldSilverWeight']);
    final osa = _money(row['old_silver_amount'] ?? row['oldSilverAmount']);
    final rowMetal = (row['metal_type'] ?? row['metalType'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final ogw = _money(row['old_gold_weight'] ?? row['oldGoldWeight']);
    final oga = _money(row['old_gold_amount'] ?? row['oldGoldAmount']);
    final lineItems = _extractSaleLinesFromApiRow(row);
    String metalType;
    if (lineItems.isNotEmpty) {
      final metals = lineItems
          .map((l) => l.metalType.trim().toLowerCase())
          .where((m) => m == 'gold' || m == 'silver')
          .toSet();
      if (metals.length == 1) {
        metalType = metals.first;
      } else if (metals.length > 1) {
        metalType = 'mixed';
      } else {
        metalType = (osw > 0.001 || osa > 0.001) ? 'silver' : 'gold';
      }
    } else if (rowMetal == 'gold' ||
        rowMetal == 'silver' ||
        rowMetal == 'mixed') {
      metalType = rowMetal;
    } else {
      metalType = (osw > 0.001 || osa > 0.001) ? 'silver' : 'gold';
    }
    double? totalWeight;
    if (lineItems.isNotEmpty) {
      var w = 0.0;
      var hasWeight = false;
      for (final l in lineItems) {
        if (l.weightGrams != null && l.weightGrams! > 0) {
          hasWeight = true;
          w += l.weightGrams!;
        }
      }
      if (hasWeight) totalWeight = w;
    } else {
      final rowWeight = _money(
        row['weight_grams'] ??
            row['weightGrams'] ??
            row['total_weight'] ??
            row['totalWeight'],
      );
      if (rowWeight > 0.001) totalWeight = rowWeight;
    }

    final saleRaw = row['sale_date'] ?? row['saleDate'];
    final d = _parseApiTransactionDate(saleRaw);
    final createdRaw = row['created_at'] ?? row['createdAt'];
    final c = _parseApiCreatedAt(createdRaw, d);

    final parts = <String>[];
    if (customer.isNotEmpty) parts.add(customer);
    if (phone.isNotEmpty) parts.add(phone);
    if (bill != null) parts.add('Bill $bill');
    if (notes.isNotEmpty) parts.add(notes);
    final desc = parts.isEmpty ? 'Sale' : parts.join(' · ');

    final rowProductType =
        (row['product_type'] ?? row['productType'] ?? '').toString().trim();
    final rowProductName =
        (row['product_name'] ?? row['productName'] ?? '').toString().trim();
    final inferredKey = rowProductType.isNotEmpty
        ? rowProductType.toLowerCase()
        : (rowProductName.isNotEmpty ? 'custom:$rowProductName' : 'other');
    final noteLabel = _saleLabelFromNotes(notes);
    final inferredLabel = rowProductName.isNotEmpty
        ? rowProductName
        : (rowProductType.isNotEmpty
            ? rowProductType
            : (noteLabel.isNotEmpty ? noteLabel : 'Product'));
    final effectiveLines = lineItems.isNotEmpty ? lineItems : null;
    final inferredProductType = rowProductType.isNotEmpty
        ? rowProductType.toLowerCase()
        : (noteLabel.isNotEmpty
            ? 'other'
            : (inferredKey.startsWith('custom:') ? 'other' : inferredKey));
    final inferredCustomProductName =
        inferredProductType == 'other' ? inferredLabel : null;

    return AppTransaction(
      id: id,
      type: TransactionType.sale,
      amount: overall,
      description: desc,
      categoryId: 'sale',
      date: d,
      createdAt: c,
      productType: inferredProductType,
      customProductName: inferredCustomProductName,
      metalType: metalType,
      weightGrams: totalWeight,
      cashAmount: cash,
      onlineAmount: online,
      remainingAmount:
          (remaining != null && remaining.abs() > 0.01) ? remaining : null,
      billNo: bill,
      saleLines: effectiveLines,
      customerName: customer.isNotEmpty ? customer : null,
      customerPhone: phone.isNotEmpty ? phone : null,
      oldGoldWeight: ogw > 0.001 ? ogw : null,
      oldGoldAmount: oga > 0.001 ? oga : null,
      oldSilverWeight: osw > 0.001 ? osw : null,
      oldSilverAmount: osa > 0.001 ? osa : null,
    );
  }

  List<SaleLineItem> _extractSaleLinesFromApiRow(Map<String, dynamic> row) {
    dynamic raw = row['products'] ??
        row['sale_products'] ??
        row['saleProducts'] ??
        row['sales_products'] ??
        row['salesProducts'] ??
        row['items'];
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      for (final k in const [
        'products',
        'sale_products',
        'sales_products',
        'items',
        'rows',
        'list',
        'data'
      ]) {
        final v = m[k];
        if (v is List || v is Map || v is String) {
          raw = v;
          break;
        }
      }
    }
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        raw = null;
      }
    }
    if (raw is Map) {
      raw = [raw];
    }
    if (raw is! List) {
      final productType =
          (row['product_type'] ?? row['productType'] ?? '').toString().trim();
      final label =
          (row['product_name'] ?? row['productName'] ?? '').toString().trim();
      final metal = (row['metal_type'] ?? row['metalType'] ?? 'gold')
          .toString()
          .toLowerCase()
          .trim();
      final amount = _money(
        row['amount'] ?? row['product_amount'] ?? row['productAmount'],
      );
      final weight = _money(
        row['weight'] ??
            row['weight_grams'] ??
            row['weightGrams'] ??
            row['grams'],
      );
      if (amount <= 0.001) return const <SaleLineItem>[];
      final key = productType.isNotEmpty
          ? productType.toLowerCase()
          : 'custom:${label.isEmpty ? 'Product' : label}';
      return <SaleLineItem>[
        SaleLineItem(
          productKey: key,
          label: label.isEmpty
              ? (productType.isEmpty ? 'Product' : productType)
              : label,
          metalType: metal == 'silver' ? 'silver' : 'gold',
          weightGrams: weight > 0.001 ? weight : null,
          amount: amount,
        ),
      ];
    }
    final out = <SaleLineItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final label = (m['product_name'] ??
              m['productName'] ??
              m['label'] ??
              m['name'] ??
              '')
          .toString()
          .trim();
      final productType =
          (m['product_type'] ?? m['productType'] ?? '').toString().trim();
      final metal = (m['metal_type'] ?? m['metalType'] ?? 'gold')
          .toString()
          .toLowerCase()
          .trim();
      final amount =
          _money(m['amount'] ?? m['product_amount'] ?? m['productAmount']);
      final weight = _money(
          m['weight'] ?? m['weight_grams'] ?? m['weightGrams'] ?? m['grams']);
      if (amount <= 0.001) continue;
      final key = productType.isNotEmpty
          ? productType.toLowerCase()
          : 'custom:${label.isEmpty ? 'Product' : label}';
      out.add(SaleLineItem(
        productKey: key,
        label: label.isEmpty
            ? (productType.isEmpty ? 'Product' : productType)
            : label,
        metalType: metal == 'silver' ? 'silver' : 'gold',
        weightGrams: weight > 0.001 ? weight : null,
        amount: amount,
      ));
    }
    return out;
  }

  String _saleMergeKey(String txnId) {
    if (txnId.startsWith('api_sale:')) {
      return txnId.substring('api_sale:'.length).trim();
    }
    return txnId.trim();
  }

  String _saleLabelFromNotes(String notes) {
    var s = notes.trim();
    if (s.isEmpty) return '';
    if (s.toLowerCase().endsWith(' sale')) {
      s = s.substring(0, s.length - 5).trim();
    }
    if (s.toLowerCase() == 'sale') return '';
    return s;
  }

  List<SaleLineItem> _mergeSaleLines(
    List<SaleLineItem>? left,
    List<SaleLineItem>? right,
  ) {
    final out = <SaleLineItem>[];
    final seen = <String>{};
    void addAll(List<SaleLineItem>? src) {
      if (src == null) return;
      for (final l in src) {
        final k =
            '${l.productKey}|${l.label}|${l.metalType}|${l.weightGrams ?? ''}|${l.amount}';
        if (seen.add(k)) out.add(l);
      }
    }

    addAll(left);
    addAll(right);
    return out;
  }

  /// GET /api/sales — merges with [fetchExpenses] bookkeeping (call [syncLedgerFromApi] or fetchSales before fetchExpenses).
  Future<void> fetchSales() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      return;
    }
    try {
      var res = await http.get(
        _apiLedgerListUri(AppConfig.salesBasePath),
        headers: await _authHeaders(),
      );
      if (res.statusCode == 400 || res.statusCode == 422) {
        res = await http.get(
          _apiUri(AppConfig.salesBasePath),
          headers: await _authHeaders(),
        );
      }
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = data is List ? data : _extractSalesList(data, body);
      final prevById = <String, AppTransaction>{};
      for (final t in _transactions.where((t) => t.isSale)) {
        prevById[t.id] = t;
        prevById[_saleMergeKey(t.id)] = t;
      }
      final bySaleKey = <String, AppTransaction>{};
      for (final e in list) {
        if (e is Map) {
          final rawRow = Map<String, dynamic>.from(e);
          final parsed = _appTransactionFromSaleApiRow(rawRow);
          final mergeKey = _saleMergeKey(parsed.id);
          final base = bySaleKey[mergeKey] ??
              prevById[parsed.id] ??
              prevById[mergeKey] ??
              parsed;
          final parsedHasLines =
              parsed.saleLines != null && parsed.saleLines!.isNotEmpty;
          final mergedLines = _mergeSaleLines(
            base.saleLines,
            parsedHasLines ? parsed.saleLines : null,
          );
          final prev = base;
          bySaleKey[mergeKey] = AppTransaction(
            id: parsed.id,
            type: parsed.type,
            amount: parsed.amount > 0 ? parsed.amount : prev.amount,
            description: parsed.description.trim().isNotEmpty
                ? parsed.description
                : prev.description,
            categoryId: parsed.categoryId,
            date: parsed.date,
            createdAt: parsed.createdAt,
            productType: (parsed.productType ?? '').trim().isNotEmpty
                ? parsed.productType
                : prev.productType,
            weightGrams: parsed.weightGrams ?? prev.weightGrams,
            customProductName:
                (parsed.customProductName ?? '').trim().isNotEmpty
                    ? parsed.customProductName
                    : prev.customProductName,
            metalType: (parsed.metalType ?? '').trim().isNotEmpty
                ? parsed.metalType
                : prev.metalType,
            cashAmount: parsed.cashAmount ?? prev.cashAmount,
            onlineAmount: parsed.onlineAmount ?? prev.onlineAmount,
            remainingAmount: parsed.remainingAmount ?? prev.remainingAmount,
            remainingPayments:
                parsed.remainingPayments ?? prev.remainingPayments,
            billNo: (parsed.billNo ?? '').trim().isNotEmpty
                ? parsed.billNo
                : prev.billNo,
            saleLines: mergedLines.isNotEmpty ? mergedLines : prev.saleLines,
            customerName: (parsed.customerName ?? '').trim().isNotEmpty
                ? parsed.customerName
                : prev.customerName,
            customerPhone: (parsed.customerPhone ?? '').trim().isNotEmpty
                ? parsed.customerPhone
                : prev.customerPhone,
            oldGoldWeight: parsed.oldGoldWeight ?? prev.oldGoldWeight,
            oldGoldAmount: parsed.oldGoldAmount ?? prev.oldGoldAmount,
            oldSilverWeight: parsed.oldSilverWeight ?? prev.oldSilverWeight,
            oldSilverAmount: parsed.oldSilverAmount ?? prev.oldSilverAmount,
            expensePayMethod: parsed.expensePayMethod ?? prev.expensePayMethod,
          );
        }
      }
      final apiSaleTxns = bySaleKey.values.toList();
      final fetchedNumericIds = <int>{};
      for (final t in apiSaleTxns) {
        final rest = t.id.startsWith('api_sale:')
            ? t.id.substring('api_sale:'.length)
            : t.id;
        final n = int.tryParse(rest);
        if (n != null) fetchedNumericIds.add(n);
      }
      final apiExps =
          _transactions.where((t) => t.id.startsWith('api_exp:')).toList();
      final localOnly = _transactions.where((t) {
        if (t.id.startsWith('api_exp:')) return false;
        if (t.isSale && t.id.startsWith('api_sale:')) return false;
        if (t.isSale) {
          final nid = int.tryParse(t.id);
          if (nid != null && fetchedNumericIds.contains(nid)) return false;
        }
        return true;
      }).toList();
      _transactions = [...apiSaleTxns, ...apiExps, ...localOnly];
      _transactions.sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        return b.createdAt.compareTo(a.createdAt);
      });
      await _storage.saveTransactions(_transactions);
    } catch (_) {
      // keep existing
    }
    notifyListeners();
  }

  String _saleNumericIdForApi(String txnId) {
    if (txnId.startsWith('api_sale:')) {
      return txnId.substring('api_sale:'.length);
    }
    return txnId;
  }

  AppTransaction _appTransactionFromExpenseApiRow(Map<String, dynamic> row) {
    final sid = row['id'];
    final catKey = row['expense_category_id'] ?? row['expenseCategoryId'];
    final catId = 'ec_$catKey';
    final amount = (row['amount'] is num)
        ? (row['amount'] as num).toDouble()
        : (double.tryParse('${row['amount']}') ?? 0.0);
    final desc = (row['description'] ?? '').toString();
    final pay =
        (row['pay_from'] ?? row['payFrom'] ?? 'cash').toString().toLowerCase();
    final expRaw = row['expense_date'] ?? row['expenseDate'];
    final d = _parseApiTransactionDate(expRaw);
    final createdRaw = row['created_at'] ?? row['createdAt'];
    final c = _parseApiCreatedAt(createdRaw, d);
    return AppTransaction(
      id: 'api_exp:$sid',
      type: TransactionType.expense,
      amount: amount,
      description: desc,
      categoryId: catId,
      date: d,
      createdAt: c,
      expensePayMethod: pay == 'online' ? 'online' : 'cash',
    );
  }

  /// GET /api/expense-categories
  Future<void> fetchExpenseCategories() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      _expenseCategoriesServerSynced = false;
      _apiExpenseCategories = [];
      _rebuildCategoryList();
      notifyListeners();
      return;
    }
    try {
      final res = await http.get(
        _apiUri(AppConfig.expenseCategoriesBasePath),
        headers: await _authHeaders(),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        notifyListeners();
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      var list = data is List ? data : _extractExpenseCategoryList(data, body);
      if (list.isEmpty) {
        list = _extractExpenseCategoryList(body, body);
      }
      final out = <ExpenseCategory>[];
      for (final e in list) {
        if (e is Map) {
          final row = Map<String, dynamic>.from(e);
          if (row['id'] == null) continue;
          out.add(ExpenseCategory.fromApiCategoryRow(row));
        }
      }
      _apiExpenseCategories = out;
      _expenseCategoriesServerSynced = true;
      _rebuildCategoryList();
    } catch (_) {
      // keep previous categories; stay on built-in + cache until next success
    }
    notifyListeners();
  }

  /// GET /api/expenses — merges server rows with local (non-api) expense txns.
  Future<void> fetchExpenses() async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) {
      return;
    }
    try {
      var res = await http.get(
        _apiLedgerListUri(AppConfig.expensesBasePath),
        headers: await _authHeaders(),
      );
      if (res.statusCode == 400 || res.statusCode == 422) {
        res = await http.get(
          _apiUri(AppConfig.expensesBasePath),
          headers: await _authHeaders(),
        );
      }
      final body = _jsonMap(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return;
      }
      dynamic data = body['data'];
      if (data is String) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }
      final list = data is List ? data : _extractExpenseList(data, body);
      final apiTxns = <AppTransaction>[];
      for (final e in list) {
        if (e is Map) {
          apiTxns.add(
              _appTransactionFromExpenseApiRow(Map<String, dynamic>.from(e)));
        }
      }
      final apiSaleRows = _transactions
          .where((t) => t.isSale && t.id.startsWith('api_sale:'))
          .toList();
      final localOnly = _transactions.where((t) {
        if (t.id.startsWith('api_exp:')) return false;
        if (t.isSale && t.id.startsWith('api_sale:')) return false;
        return true;
      }).toList();
      _transactions = [...apiSaleRows, ...apiTxns, ...localOnly];
      _transactions.sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        if (byDate != 0) return byDate;
        return b.createdAt.compareTo(a.createdAt);
      });
      await _storage.saveTransactions(_transactions);
    } catch (_) {
      // keep existing
    }
    notifyListeners();
  }

  // ---- Theme ----
  void toggleTheme() {
    _isDark = !_isDark;
    _storage.saveTheme(_isDark);
    notifyListeners();
  }

  // ---- Tab nav ----
  void setTab(int index) {
    _currentTab = index;
    notifyListeners();
  }

  Future<void> refreshForTab(int index) async {
    final tok = await _storage.getAuthToken();
    if (tok == null || tok.trim().isEmpty) return;
    switch (index) {
      case 0: // Dashboard
        await syncLedgerFromApi();
        await fetchCurrentMetalRatesFromApi();
        await syncStoreBalanceFromApi();
        await fetchSelfBalanceTransferHistory();
        break;
      case 1: // Sales
        await fetchProductTypes();
        await syncLedgerFromApi();
        break;
      case 2: // Customers
        await fetchOrders();
        await fetchChits();
        await fetchOldBalances();
        await fetchSelfBalanceTransferHistory();
        break;
      case 3: // Expense
        await fetchExpenseCategories();
        await fetchSuppliers();
        await syncLedgerFromApi();
        break;
      case 4: // History
        await syncLedgerFromApi();
        await fetchSelfBalanceTransferHistory();
        break;
      case 5: // Reports
        await syncLedgerFromApi();
        await fetchSelfBalanceTransferHistory();
        break;
      default:
        break;
    }
  }

  void setUser(String name) {
    _loggedInUser = _sanitizeDisplayUserName(name);
    notifyListeners();
  }

  /// Call after [StorageService.logout] so [hasSessionToken] matches removed token.
  void clearSessionFlag() {
    _sessionHasToken = false;
    notifyListeners();
  }

  Uri _apiUri(String path) {
    final base = AppConfig.baseUrl.endsWith('/')
        ? AppConfig.baseUrl.substring(0, AppConfig.baseUrl.length - 1)
        : AppConfig.baseUrl;
    final p = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$p');
  }

  /// GET list endpoints often default to a small page size — request a large window.
  Uri _apiLedgerListUri(String path) {
    return _apiUri(path).replace(
      queryParameters: <String, String>{'limit': '10000'},
    );
  }

  Map<String, dynamic> _jsonMap(String raw) {
    if (raw.trim().isEmpty) return const {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) {
        return Map<String, dynamic>.from(d);
      }
      return const {};
    } catch (_) {
      return const {};
    }
  }

  /// Normalizes GET /api/chit list payloads: `data` may be a List or a Map
  /// holding the list under common keys.
  List<dynamic> _extractChitList(dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'chits',
        'rows',
        'items',
        'list',
        'records',
        'results',
        'data',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>['chits', 'rows', 'items', 'list', 'records']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  List<dynamic> _extractOldBalanceList(
      dynamic data, Map<String, dynamic> body) {
    if (data is List) return data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      for (final key in <String>[
        'oldBalances',
        'old_balances',
        'rows',
        'items',
        'list',
        'records',
        'results',
        'data',
      ]) {
        final v = map[key];
        if (v is List) return v;
      }
    }
    for (final key in <String>[
      'oldBalances',
      'old_balances',
      'rows',
      'items'
    ]) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  bool _isProductTypeRowList(List<dynamic> list) {
    if (list.isEmpty) return true;
    final first = list.first;
    if (first is! Map) return false;
    final m = Map<String, dynamic>.from(first);
    return m.containsKey('product_type') ||
        m.containsKey('productType') ||
        (m.containsKey('id') &&
            (m.containsKey('name') || m.containsKey('product_type')));
  }

  List<dynamic>? _findProductTypeListInMap(Map<String, dynamic> map) {
    for (final v in map.values) {
      if (v is List && _isProductTypeRowList(v)) return v;
      if (v is String) {
        try {
          final inner = jsonDecode(v);
          if (inner is List && _isProductTypeRowList(inner)) return inner;
          if (inner is Map) {
            final nested =
                _findProductTypeListInMap(Map<String, dynamic>.from(inner));
            if (nested != null) return nested;
          }
        } catch (_) {}
      }
      if (v is Map) {
        final nested = _findProductTypeListInMap(Map<String, dynamic>.from(v));
        if (nested != null) return nested;
      }
    }
    return null;
  }

  /// Handles `data: [...]`, nested maps, stringified JSON, or camelCase keys.
  List<dynamic> _extractProductTypesJsonList(
    String rawBody,
    Map<String, dynamic> body,
  ) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is List && _isProductTypeRowList(decoded)) {
        return decoded;
      }
      if (decoded is Map) {
        final dm = Map<String, dynamic>.from(decoded);
        final deep = _findProductTypeListInMap(dm);
        if (deep != null) return deep;
      }
    } catch (_) {}

    final fromBody = _findProductTypeListInMap(body);
    if (fromBody != null) return fromBody;

    dynamic data = body['data'];
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }
    if (data is List) return data;
    if (data is Map) {
      final m = Map<String, dynamic>.from(data);
      for (final key in [
        'productTypes',
        'product_types',
        'items',
        'rows',
        'records',
        'types',
        'list',
        'results',
        'payload',
      ]) {
        final v = m[key];
        if (v is List) return v;
      }
      final deep = _findProductTypeListInMap(m);
      if (deep != null) return deep;
    }
    for (final key in ['productTypes', 'product_types', 'items', 'payload']) {
      final v = body[key];
      if (v is List) return v;
    }
    return const [];
  }

  ApiProductType? _parseProductTypeFromEnvelope(Map<String, dynamic> body) {
    final data = body['data'];
    if (data is Map) {
      final t = ApiProductType.fromJson(Map<String, dynamic>.from(data));
      if (t.id.isNotEmpty) return t;
    }
    if (body['id'] != null || body['_id'] != null) {
      final t = ApiProductType.fromJson(body);
      if (t.id.isNotEmpty) return t;
    }
    return null;
  }

  /// Formats express-validator style `{ message, errors: [{ msg, path }] }` for UI.
  String _apiErrorMessage(Map<String, dynamic> body) {
    final base =
        (body['message'] ?? body['error'] ?? 'Request failed').toString();
    final errs = body['errors'];
    if (errs is! List || errs.isEmpty) return base;

    final parts = <String>[];
    for (final e in errs) {
      if (e is Map) {
        final m = Map<String, dynamic>.from(e);
        final msg = (m['msg'] ?? m['message'] ?? '').toString();
        if (msg.isEmpty) continue;
        final loc = m['path'] ?? m['param'] ?? m['field'];
        parts.add(loc != null && '$loc'.isNotEmpty ? '$loc: $msg' : msg);
      } else {
        parts.add(e.toString());
      }
    }
    if (parts.isEmpty) return base;
    return '$base — ${parts.join('; ')}';
  }

  String _friendlyNetworkError(Object e) {
    if (e is SocketException) {
      return _networkUnreachableUserMessage();
    }
    final s = e.toString();
    if (s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('No address associated with hostname') ||
        s.contains('Connection refused') ||
        s.contains('Connection timed out') ||
        s.contains('Network is unreachable') ||
        s.contains('HandshakeException')) {
      return _networkUnreachableUserMessage();
    }
    return s;
  }

  String _networkUnreachableUserMessage() =>
      'Cannot reach the API server (${AppConfig.baseUrl}). '
      'Check internet, DNS, and VPN. If your API host differs, run or build with '
      '--dart-define=API_BASE_URL=https://your-api-host (no trailing slash).';

  Future<Map<String, String>> _authHeaders() async {
    final token = await _storage.getAuthToken();
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null && token.trim().isNotEmpty) {
      final t = token.trim();
      final bearer = t.toLowerCase().startsWith('bearer ') ? t : 'Bearer $t';
      headers['Authorization'] = bearer;
    }
    return headers;
  }

  /// Sale date as ISO-8601 (many backends validate with isISO8601()).
  String _saleDateIso(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return d.toIso8601String();
  }

  /// MySQL DATE / simple APIs often expect `YYYY-MM-DD`.
  String _orderDateOnly(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  /// `YYYY-MM-DD` from API → local calendar date (avoid UTC midnight shifting the day).
  /// Full ISO strings → parsed then converted to local for display-consistent wall time.
  DateTime _parseApiTransactionDate(dynamic raw, {DateTime? fallback}) {
    if (raw == null) return fallback ?? DateTime.now();
    final s = raw.toString().trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (m != null) {
      return DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    final p = DateTime.tryParse(s);
    if (p == null) return fallback ?? DateTime.now();
    return p.toLocal();
  }

  DateTime _parseApiCreatedAt(dynamic raw, DateTime fallback) {
    if (raw == null) return fallback;
    final p = DateTime.tryParse(raw.toString().trim());
    if (p == null) return fallback;
    return p.toLocal();
  }

  /// Backend validates `products[].productType` as a 2–100 char label, not DB id.
  String _saleLineProductTypeForApi(String productKey, SaleLineItem l) {
    if (productKey.startsWith('custom:')) {
      return 'other';
    }
    if (productKey.startsWith('api:')) {
      var s = l.label.trim();
      if (s.length < 2) {
        s = 'Product ${productKey.substring(4)}';
      }
      if (s.length > 100) {
        s = s.substring(0, 100);
      }
      return s;
    }
    var slug = productKey.trim();
    if (slug.length < 2) {
      slug = l.label.trim().isNotEmpty ? l.label.trim() : 'Product';
    }
    if (slug.length < 2) {
      slug = 'Product';
    }
    if (slug.length > 100) {
      slug = slug.substring(0, 100);
    }
    return slug;
  }

  // ---- Add Sale ----
  Future<bool> addSale({
    required double amount,
    required String customerName,
    required String phoneNumber,
    required String productType,
    required double? weightGrams,
    required String note,
    required DateTime date,
    String metalType = 'gold',
    double? cashAmount,
    double? onlineAmount,
    double? remainingAmount,
    String? billNo,
    String? customProductName,
    List<SaleLineItem>? saleLines,
    double? oldGoldWeight,
    double? oldGoldAmount,
    double? oldSilverWeight,
    double? oldSilverAmount,
  }) async {
    final prod = GoldProduct.byId(productType);
    final prodLabel = productType == 'other' && customProductName != null
        ? customProductName
        : prod.name;
    _lastApiError = null;
    String localId = _uuid.v4();
    try {
      final authToken = await _storage.getAuthToken();
      if (authToken == null || authToken.trim().isEmpty) {
        _lastApiError =
            'No login token. Please log out and sign in again to refresh your session.';
        return false;
      }
      final linesPayload = (saleLines ?? const <SaleLineItem>[]).map((l) {
        final key = l.productKey;
        final productTypeStr = _saleLineProductTypeForApi(key, l);
        final w = l.weightGrams ?? 0.0;
        return {
          'productType': productTypeStr,
          'productName': l.label,
          'label': l.label,
          'metalType': l.metalType,
          'weight': w,
          'weightGrams': w,
          'amount': l.amount,
        };
      }).toList();
      final cn = customerName.trim().isEmpty ? 'Customer' : customerName.trim();
      final ph = phoneNumber.trim();
      final payload = <String, dynamic>{
        'billNo': (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
        'customerName': cn,
        'phoneNumber': ph,
        'customer_name': cn,
        'phone_number': ph,
        'overallAmount': amount,
        'cashPayment': cashAmount ?? 0,
        'onlinePayment': onlineAmount ?? 0,
        'remainingAmount': remainingAmount ?? 0,
        'oldGoldWeight': oldGoldWeight ?? 0,
        'oldGoldAmount': oldGoldAmount ?? 0,
        'oldSilverWeight': oldSilverWeight ?? 0,
        'oldSilverAmount': oldSilverAmount ?? 0,
        'notes': note.trim(),
        'saleDate': _saleDateIso(date),
        'status': 'pending',
        'products': linesPayload,
      };
      final res = await http.post(
        _apiUri(AppConfig.salesBasePath),
        headers: await _authHeaders(),
        body: jsonEncode(payload),
      );
      final body = _jsonMap(res.body);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          final sid = data['saleId'];
          if (sid != null) localId = 'api_sale:${sid.toString()}';
        }
      } else {
        _lastApiError = _apiErrorMessage(body);
        return false;
      }
    } catch (_) {
      _lastApiError = 'Network/API error while saving sale';
      return false;
    }

    final txn = AppTransaction(
      id: localId,
      type: TransactionType.sale,
      amount: amount,
      description: note.isEmpty ? '$prodLabel Sale' : note,
      categoryId: 'sale',
      date: date,
      createdAt: DateTime.now(),
      productType: productType,
      weightGrams: weightGrams,
      metalType: metalType,
      cashAmount: cashAmount,
      onlineAmount: onlineAmount,
      remainingAmount: remainingAmount,
      billNo: billNo,
      saleLines: saleLines,
      customerName:
          customerName.trim().isEmpty ? 'Customer' : customerName.trim(),
      customerPhone: phoneNumber.trim(),
      customProductName: customProductName,
      oldGoldWeight: oldGoldWeight,
      oldGoldAmount: oldGoldAmount,
      oldSilverWeight: oldSilverWeight,
      oldSilverAmount: oldSilverAmount,
    );
    _transactions.insert(0, txn);
    await _storage.saveTransactions(_transactions);
    notifyListeners();
    return true;
  }

  // ---- Customer Orders ----
  /// Returns null on success, or an error message (validation / network).
  Future<String?> addCustomerOrder({
    required String customerName,
    required String customerPhone,
    required String productType,
    String metalType = 'gold',
    String? customProductName,
    String? billNo,
    String? note,
    DateTime? date,
    double? weightGrams,
    List<SaleLineItem>? orderLines,
    required double totalAmount,
    required double advanceCashAmount,
    required double advanceOnlineAmount,
    double? oldGoldWeight,
    double? oldGoldAmount,
    double? oldSilverWeight,
    double? oldSilverAmount,
  }) async {
    final oldMetalTotal =
        (oldGoldAmount ?? 0) + (oldSilverAmount ?? 0);
    final paidVal =
        advanceCashAmount + advanceOnlineAmount + oldMetalTotal;
    final orderDate = date ?? DateTime.now();
    final pendingRaw = totalAmount -
        advanceCashAmount -
        advanceOnlineAmount -
        oldMetalTotal;
    final pendingBalance = pendingRaw < 0 ? 0.0 : pendingRaw;

    final authToken = await _storage.getAuthToken();
    if (authToken != null && authToken.trim().isNotEmpty) {
      try {
        final productsSummary = customProductName?.trim();
        final noteTrim = (note ?? '').trim();
        final linesPayload = (orderLines ?? const <SaleLineItem>[]).map((l) {
          final key = l.productKey;
          final productTypeStr = _saleLineProductTypeForApi(key, l);
          final w = l.weightGrams ?? 0.0;
          return {
            'productType': productTypeStr,
            'productName': l.label,
            'label': l.label,
            'metalType': l.metalType,
            'weight': w,
            'weightGrams': w,
            'amount': l.amount,
          };
        }).toList();
        final notesCombined = [
          if (productsSummary != null && productsSummary.isNotEmpty)
            'Products: $productsSummary',
          if (noteTrim.isNotEmpty) noteTrim,
        ].join('\n');

        final payload = <String, dynamic>{
          'billNo': (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
          'customerName': customerName.trim(),
          'phoneNumber': customerPhone.trim(),
          'totalAmount': totalAmount,
          'advanceCashAmount': advanceCashAmount,
          'advanceOnlineAmount': advanceOnlineAmount,
          'oldGoldWeight': oldGoldWeight ?? 0,
          'oldGoldAmount': oldGoldAmount ?? 0,
          'oldSilverWeight': oldSilverWeight ?? 0,
          'oldSilverAmount': oldSilverAmount ?? 0,
          'pendingBalance': pendingBalance,
          'notes': notesCombined.isEmpty ? null : notesCombined,
          'orderDate': _orderDateOnly(orderDate),
          if (linesPayload.isNotEmpty) 'products': linesPayload,
          if (linesPayload.isNotEmpty) 'orderProducts': linesPayload,
          if (linesPayload.isNotEmpty) 'items': linesPayload,
        };

        final res = await http.post(
          _apiUri(AppConfig.ordersBasePath),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }

        String serverId = '';
        final data = body['data'];
        if (data is Map) {
          final oid = data['orderId'] ?? data['id'];
          if (oid != null) serverId = oid.toString().trim();
        }

        if (serverId.isEmpty) {
          await fetchOrders();
        } else {
          final order = CustomerOrder(
            id: serverId,
            customerName: customerName.trim(),
            customerPhone: customerPhone.trim(),
            productType: productType,
            metalType: metalType,
            customProductName: customProductName,
            billNo: (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
            note: noteTrim.isEmpty ? null : noteTrim,
            date: orderDate,
            weightGrams: weightGrams,
            totalAmount: totalAmount,
            paidAmount: paidVal,
            orderLines: orderLines,
            advanceCashAmount: advanceCashAmount,
            advanceOnlineAmount: advanceOnlineAmount,
            oldGoldWeight: oldGoldWeight,
            oldGoldAmount: oldGoldAmount,
            oldSilverWeight: oldSilverWeight,
            oldSilverAmount: oldSilverAmount,
            status: (paidVal >= totalAmount)
                ? OrderStatus.settled
                : OrderStatus.pending,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          _orders.removeWhere((o) => o.id == serverId);
          _orders.insert(0, order);
          await _storage.saveOrders(_orders);
        }

        if (paidVal > 0) {
          // Server-backed order creation already persists advance/balance. Avoid
          // posting an extra sale from client, and refresh sales from API instead.
          await fetchSales();
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    final order = CustomerOrder(
      id: _uuid.v4(),
      customerName: customerName,
      customerPhone: customerPhone,
      productType: productType,
      metalType: metalType,
      customProductName: customProductName,
      billNo: billNo,
      note: (note ?? '').trim().isEmpty ? null : note!.trim(),
      date: orderDate,
      weightGrams: weightGrams,
      totalAmount: totalAmount,
      paidAmount: paidVal,
      orderLines: orderLines,
      advanceCashAmount: advanceCashAmount,
      advanceOnlineAmount: advanceOnlineAmount,
      oldGoldWeight: oldGoldWeight,
      oldGoldAmount: oldGoldAmount,
      oldSilverWeight: oldSilverWeight,
      oldSilverAmount: oldSilverAmount,
      status:
          (paidVal >= totalAmount) ? OrderStatus.settled : OrderStatus.pending,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _orders.insert(0, order);
    await _storage.saveOrders(_orders);

    if (paidVal > 0) {
      await addSale(
        amount: paidVal,
        customerName: order.customerName,
        phoneNumber: order.customerPhone,
        metalType: metalType,
        productType: productType,
        weightGrams: weightGrams,
        note: 'Advance (${order.customerName})',
        date: orderDate,
        cashAmount: advanceCashAmount,
        onlineAmount: advanceOnlineAmount,
        billNo: billNo,
        customProductName: customProductName,
        saleLines: orderLines,
        oldGoldWeight: oldGoldWeight,
        oldGoldAmount: oldGoldAmount,
        oldSilverWeight: oldSilverWeight,
        oldSilverAmount: oldSilverAmount,
      );
    }
    notifyListeners();
    return null;
  }

  Future<String?> updateCustomerOrderFull({
    required String orderId,
    required String customerName,
    required String customerPhone,
    required String productType,
    String metalType = 'gold',
    String? customProductName,
    String? billNo,
    String? note,
    DateTime? date,
    double? weightGrams,
    List<SaleLineItem>? orderLines,
    required double totalAmount,
    required double advanceCashAmount,
    required double advanceOnlineAmount,
    double? oldGoldWeight,
    double? oldGoldAmount,
    double? oldSilverWeight,
    double? oldSilverAmount,
  }) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx == -1) return 'Order not found';
    final base = _orders[idx];
    final oldMetalTotal =
        (oldGoldAmount ?? 0) + (oldSilverAmount ?? 0);
    final paidVal =
        advanceCashAmount + advanceOnlineAmount + oldMetalTotal;
    final orderDate = date ?? base.date;
    final pendingRaw = totalAmount -
        advanceCashAmount -
        advanceOnlineAmount -
        oldMetalTotal;
    final pendingBalance = pendingRaw < 0 ? 0.0 : pendingRaw;
    final nextStatus =
        pendingBalance <= 0.0001 ? OrderStatus.settled : OrderStatus.pending;

    final authToken = await _storage.getAuthToken();
    if (authToken != null && authToken.trim().isNotEmpty) {
      try {
        final productsSummary = customProductName?.trim();
        final noteTrim = (note ?? '').trim();
        final linesPayload = (orderLines ?? const <SaleLineItem>[]).map((l) {
          final key = l.productKey;
          final productTypeStr = _saleLineProductTypeForApi(key, l);
          final w = l.weightGrams ?? 0.0;
          return {
            'productType': productTypeStr,
            'productName': l.label,
            'label': l.label,
            'metalType': l.metalType,
            'weight': w,
            'weightGrams': w,
            'amount': l.amount,
          };
        }).toList();
        final notesCombined = [
          if (productsSummary != null && productsSummary.isNotEmpty)
            'Products: $productsSummary',
          if (noteTrim.isNotEmpty) noteTrim,
        ].join('\n');
        final payload = <String, dynamic>{
          if ((base.customerId ?? '').trim().isNotEmpty)
            'customerId': base.customerId!.trim(),
          if ((base.customerId ?? '').trim().isNotEmpty)
            'customer_id': base.customerId!.trim(),
          'billNo': (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
          'customerName': customerName.trim(),
          'customer_name': customerName.trim(),
          'phoneNumber': customerPhone.trim(),
          'phone_number': customerPhone.trim(),
          'totalAmount': totalAmount,
          'advanceCashAmount': advanceCashAmount,
          'advanceOnlineAmount': advanceOnlineAmount,
          'oldGoldWeight': oldGoldWeight ?? 0,
          'oldGoldAmount': oldGoldAmount ?? 0,
          'oldSilverWeight': oldSilverWeight ?? 0,
          'oldSilverAmount': oldSilverAmount ?? 0,
          'pendingBalance': pendingBalance,
          'notes': notesCombined.isEmpty ? null : notesCombined,
          'orderDate': _orderDateOnly(orderDate),
          'status': nextStatus == OrderStatus.settled ? 'completed' : 'pending',
          'completionDate': nextStatus == OrderStatus.settled
              ? DateTime.now().toIso8601String()
              : null,
          if (linesPayload.isNotEmpty) 'products': linesPayload,
          if (linesPayload.isNotEmpty) 'orderProducts': linesPayload,
          if (linesPayload.isNotEmpty) 'items': linesPayload,
        };
        final res = await http.put(
          _apiUri(
              '${AppConfig.ordersBasePath}/${Uri.encodeComponent(orderId)}'),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    final updated = CustomerOrder(
      id: base.id,
      customerId: base.customerId,
      customerName: customerName.trim(),
      customerPhone: customerPhone.trim(),
      productType: productType,
      metalType: metalType,
      customProductName: customProductName,
      billNo: (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
      note: (note ?? '').trim().isEmpty ? null : note!.trim(),
      date: orderDate,
      weightGrams: weightGrams,
      totalAmount: totalAmount,
      paidAmount: paidVal,
      orderLines: orderLines,
      advanceCashAmount: advanceCashAmount,
      advanceOnlineAmount: advanceOnlineAmount,
      oldGoldWeight: oldGoldWeight,
      oldGoldAmount: oldGoldAmount,
      oldSilverWeight: oldSilverWeight,
      oldSilverAmount: oldSilverAmount,
      status: nextStatus,
      createdAt: base.createdAt,
      updatedAt: DateTime.now(),
    );
    _orders[idx] = updated;
    await _storage.saveOrders(_orders);
    notifyListeners();
    return null;
  }

  /// Settles order payment by updating the order directly via PUT /api/orders/:id.
  Future<String?> settleOrderPayment(
    String orderId, {
    double cashAmount = 0,
    double onlineAmount = 0,
    double? oldGoldAmount,
    double? oldGoldWeight,
    double? oldSilverAmount,
    double? oldSilverWeight,
    String? customerId,
    String? customerName,
    String? customerPhone,
  }) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx == -1) return 'Order not found';

    final totalPayment = cashAmount +
        onlineAmount +
        (oldGoldAmount ?? 0) +
        (oldSilverAmount ?? 0);
    if (totalPayment <= 0) return 'Enter a payment amount';

    var fallbackCustomerName = _orders[idx].customerName.trim();
    var fallbackCustomerPhone = _orders[idx].customerPhone.trim();
    final ovName = (customerName ?? '').trim();
    final ovPhone = (customerPhone ?? '').trim();
    if (ovName.isNotEmpty) fallbackCustomerName = ovName;
    if (ovPhone.isNotEmpty) fallbackCustomerPhone = ovPhone;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final fresh = await _fetchSingleOrder(orderId);
        final baseOrder = fresh ?? _orders[idx];
        final snapName = (customerName ?? '').trim().isNotEmpty
            ? customerName!.trim()
            : baseOrder.customerName.trim();
        final snapPhone = (customerPhone ?? '').trim().isNotEmpty
            ? customerPhone!.trim()
            : baseOrder.customerPhone.trim();
        final snapCustomerId = (customerId ?? '').trim().isNotEmpty
            ? customerId!.trim()
            : (baseOrder.customerId ?? '').trim();
        if (snapName.isEmpty) return 'Customer name is required';

        final nextAdvanceCash = baseOrder.advanceCashAmount + cashAmount;
        final nextAdvanceOnline = baseOrder.advanceOnlineAmount + onlineAmount;
        final nextOldGoldAmount =
            (baseOrder.oldGoldAmount ?? 0) + (oldGoldAmount ?? 0);
        final nextOldSilverAmount =
            (baseOrder.oldSilverAmount ?? 0) + (oldSilverAmount ?? 0);
        final nextOldGoldWeight = oldGoldWeight ?? baseOrder.oldGoldWeight ?? 0;
        final nextOldSilverWeight =
            oldSilverWeight ?? baseOrder.oldSilverWeight ?? 0;
        final nextPendingRaw = baseOrder.totalAmount -
            nextAdvanceCash -
            nextAdvanceOnline -
            nextOldGoldAmount -
            nextOldSilverAmount;
        final nextPending = nextPendingRaw < 0 ? 0.0 : nextPendingRaw;
        final nextStatus = nextPending <= 0.0001 ? 'completed' : 'pending';

        final payload = <String, dynamic>{
          if (snapCustomerId.isNotEmpty) 'customerId': snapCustomerId,
          if (snapCustomerId.isNotEmpty) 'customer_id': snapCustomerId,
          'customerName': snapName,
          'customer_name': snapName,
          'phoneNumber': snapPhone,
          'phone_number': snapPhone,
          'totalAmount': baseOrder.totalAmount,
          'advanceCashAmount': nextAdvanceCash,
          'advanceOnlineAmount': nextAdvanceOnline,
          'oldGoldWeight': nextOldGoldWeight,
          'oldGoldAmount': nextOldGoldAmount,
          'oldSilverWeight': nextOldSilverWeight,
          'oldSilverAmount': nextOldSilverAmount,
          'pendingBalance': nextPending,
          'notes':
              (baseOrder.note ?? '').trim().isEmpty ? null : baseOrder.note,
          'status': nextStatus,
          'completionDate': nextStatus == 'completed'
              ? DateTime.now().toIso8601String()
              : null,
        };
        final bill = (baseOrder.billNo ?? '').trim();
        if (bill.isNotEmpty) payload['billNo'] = bill;

        final res = await http.put(
          _apiUri(
              '${AppConfig.ordersBasePath}/${Uri.encodeComponent(orderId)}'),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }

        final snapMetal = baseOrder.metalType;
        final snapPt = baseOrder.productType;
        final snapCustom = baseOrder.customProductName;

        await fetchOrders();

        if (totalPayment > 0) {
          await addSale(
            amount: totalPayment,
            customerName: snapName,
            phoneNumber: snapPhone,
            metalType: snapMetal,
            productType: snapPt,
            weightGrams: null,
            note: 'Settlement ($snapName)',
            date: DateTime.now(),
            cashAmount: cashAmount,
            onlineAmount: onlineAmount,
            customProductName: snapCustom,
            oldGoldWeight: oldGoldWeight,
            oldGoldAmount: oldGoldAmount,
            oldSilverWeight: oldSilverWeight,
            oldSilverAmount: oldSilverAmount,
          );
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _orders[idx].paidAmount += totalPayment;
    if (_orders[idx].paidAmount >= _orders[idx].totalAmount) {
      _orders[idx].status = OrderStatus.settled;
    }
    await _storage.saveOrders(_orders);

    if (totalPayment > 0) {
      final cn =
          fallbackCustomerName.isEmpty ? 'Customer' : fallbackCustomerName;
      await addSale(
        amount: totalPayment,
        customerName: cn,
        phoneNumber: fallbackCustomerPhone,
        metalType: _orders[idx].metalType,
        productType: _orders[idx].productType,
        weightGrams: null,
        note: 'Settlement ($cn)',
        date: DateTime.now(),
        cashAmount: cashAmount,
        onlineAmount: onlineAmount,
        customProductName: _orders[idx].customProductName,
        oldGoldWeight: oldGoldWeight,
        oldGoldAmount: oldGoldAmount,
        oldSilverWeight: oldSilverWeight,
        oldSilverAmount: oldSilverAmount,
      );
    }
    notifyListeners();
    return null;
  }

  Future<String?> updateOrderBasic({
    required String orderId,
    required String customerName,
    required String customerPhone,
    String? billNo,
    String? note,
  }) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx == -1) return 'Order not found';
    final baseOrder = _orders[idx];
    final name = customerName.trim();
    if (name.isEmpty) return 'Customer name is required';
    final phone = customerPhone.trim();

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final fresh = await _fetchSingleOrder(orderId);
        final o = fresh ?? baseOrder;
        final pending = o.pendingDue;
        final status = pending <= 0.0001 ? 'completed' : 'pending';

        final payload = <String, dynamic>{
          if ((o.customerId ?? '').trim().isNotEmpty)
            'customerId': o.customerId!.trim(),
          if ((o.customerId ?? '').trim().isNotEmpty)
            'customer_id': o.customerId!.trim(),
          'customerName': name,
          'customer_name': name,
          'phoneNumber': phone,
          'phone_number': phone,
          'totalAmount': o.totalAmount,
          'advanceCashAmount': o.advanceCashAmount,
          'advanceOnlineAmount': o.advanceOnlineAmount,
          'oldGoldWeight': o.oldGoldWeight ?? 0,
          'oldGoldAmount': o.oldGoldAmount ?? 0,
          'oldSilverWeight': o.oldSilverWeight ?? 0,
          'oldSilverAmount': o.oldSilverAmount ?? 0,
          'pendingBalance': pending,
          'status': status,
          'notes': (note ?? '').trim().isEmpty ? null : note!.trim(),
          'orderDate': _orderDateOnly(o.date),
          'completionDate':
              status == 'completed' ? (o.updatedAt.toIso8601String()) : null,
        };
        final b = (billNo ?? '').trim();
        if (b.isNotEmpty) payload['billNo'] = b;

        final res = await http.put(
          _apiUri(
              '${AppConfig.ordersBasePath}/${Uri.encodeComponent(orderId)}'),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        await fetchOrders();
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    final updated = CustomerOrder(
      id: baseOrder.id,
      customerId: baseOrder.customerId,
      customerName: name,
      customerPhone: phone,
      productType: baseOrder.productType,
      metalType: baseOrder.metalType,
      customProductName: baseOrder.customProductName,
      billNo: (billNo ?? '').trim().isEmpty ? null : billNo!.trim(),
      note: (note ?? '').trim().isEmpty ? null : note!.trim(),
      date: baseOrder.date,
      weightGrams: baseOrder.weightGrams,
      totalAmount: baseOrder.totalAmount,
      paidAmount: baseOrder.paidAmount,
      orderLines: baseOrder.orderLines,
      advanceCashAmount: baseOrder.advanceCashAmount,
      advanceOnlineAmount: baseOrder.advanceOnlineAmount,
      oldGoldWeight: baseOrder.oldGoldWeight,
      oldGoldAmount: baseOrder.oldGoldAmount,
      oldSilverWeight: baseOrder.oldSilverWeight,
      oldSilverAmount: baseOrder.oldSilverAmount,
      status: baseOrder.status,
      createdAt: baseOrder.createdAt,
      updatedAt: DateTime.now(),
    );
    _orders[idx] = updated;
    await _storage.saveOrders(_orders);
    notifyListeners();
    return null;
  }

  Future<String?> deleteOrder(String id) async {
    final idx = _orders.indexWhere((o) => o.id == id);
    if (idx == -1) return 'Order not found';
    final order = _orders[idx];
    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final res = await http.delete(
          _apiUri('${AppConfig.ordersBasePath}/${Uri.encodeComponent(id)}'),
          headers: await _authHeaders(),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }
    _orders.removeWhere((o) => o.id == id);
    await _storage.saveOrders(_orders);
    await _reduceStoreBalancesForDelete(
      cashAmount: order.advanceCashAmount,
      onlineAmount: order.advanceOnlineAmount,
    );
    notifyListeners();
    return null;
  }

  // Group unique customers correctly
  List<Map<String, dynamic>> get uniqueCustomers {
    final map = <String, Map<String, dynamic>>{};
    for (var o in _orders) {
      final key = '${o.customerName}_${o.customerPhone}'.toLowerCase();
      if (!map.containsKey(key)) {
        map[key] = {
          'name': o.customerName,
          'phone': o.customerPhone,
          'totalOrders': 0,
          'totalAmount': 0.0,
          'amountAfterAdvance': 0.0,
          'pendingDue': 0.0,
          'lastOrderDate': o.createdAt,
        };
      }
      map[key]!['totalOrders'] = (map[key]!['totalOrders'] as int) + 1;
      map[key]!['totalAmount'] =
          (map[key]!['totalAmount'] as double) + o.totalAmount;
      final advancePaid = o.advanceCashAmount +
          o.advanceOnlineAmount +
          (o.oldGoldAmount ?? 0) +
          (o.oldSilverAmount ?? 0);
      final afterAdvance = (o.totalAmount - advancePaid) < 0
          ? 0.0
          : (o.totalAmount - advancePaid);
      map[key]!['amountAfterAdvance'] =
          (map[key]!['amountAfterAdvance'] as double) + afterAdvance;
      final due = o.pendingDue;
      if (due > 0) {
        map[key]!['pendingDue'] = (map[key]!['pendingDue'] as double) + due;
      }
      if (o.createdAt.isAfter(map[key]!['lastOrderDate'] as DateTime)) {
        map[key]!['lastOrderDate'] = o.createdAt;
      }
    }
    final list = map.values.toList();
    list.sort((a, b) => (b['lastOrderDate'] as DateTime)
        .compareTo(a['lastOrderDate'] as DateTime));
    return list;
  }

  // ---- Chit ----
  /// Returns null on success, or an error message.
  Future<String?> addChitEntry({
    required String customerName,
    required String customerPhone,
    double amount = 0,
    double? monthlyAmount,
  }) async {
    final name = customerName.trim();
    final phone = customerPhone.trim();
    final total = amount < 0 ? 0.0 : amount;
    final apiTotalAmount = total > 0 ? total : _chitApiTotalAmountSentinel;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        if (name.isEmpty) return 'Enter customer name';
        if (phone.isEmpty) return 'Enter phone number';
        final payload = <String, dynamic>{
          'customerName': name,
          'customer_name': name,
          'phoneNumber': phone,
          'phone_number': phone,
          'totalAmount': apiTotalAmount,
          'total_amount': apiTotalAmount,
        };
        if (monthlyAmount != null && monthlyAmount > 0) {
          payload['monthlyAmount'] = monthlyAmount;
          payload['monthly_amount'] = monthlyAmount;
        }
        final res = await http.post(
          _apiUri(AppConfig.chitBasePath),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        String serverId = '';
        final data = body['data'];
        if (data is Map) {
          final cid = data['chitId'] ?? data['id'] ?? data['chit_id'];
          if (cid != null) serverId = cid.toString().trim();
        }
        if (serverId.isEmpty) {
          await fetchChits();
        } else {
          final entry = ChitEntry(
            id: serverId,
            customerName: name,
            customerPhone: phone,
            totalAmount: total,
            paidAmount: 0,
            monthlyAmount: monthlyAmount,
            repayments: [],
            createdAt: DateTime.now(),
          );
          _chitEntries.removeWhere((c) => c.id == serverId);
          _chitEntries.insert(0, entry);
          await _storage.saveChitEntries(_chitEntries);
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    final entry = ChitEntry(
      id: _uuid.v4(),
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      paidAmount: 0,
      monthlyAmount: monthlyAmount,
      repayments: [],
      createdAt: DateTime.now(),
    );
    _chitEntries.insert(0, entry);
    await _storage.saveChitEntries(_chitEntries);
    notifyListeners();
    return null;
  }

  /// PUT /api/chit/:id — updates customer and optional target total.
  Future<String?> updateChitEntry(
    String chitId, {
    required String customerName,
    required String customerPhone,
    double amount = 0,
  }) async {
    final tid = chitId.trim();
    if (tid.isEmpty) return 'Invalid chit';
    final idx = _chitEntries.indexWhere((c) => c.id == tid);
    if (idx == -1) return 'Chit not found';

    final name = customerName.trim();
    final phone = customerPhone.trim();
    final total = amount < 0 ? 0.0 : amount;
    final apiTotalAmount = total > 0 ? total : _chitApiTotalAmountSentinel;
    if (name.isEmpty) return 'Enter customer name';
    if (phone.isEmpty) return 'Enter phone number';
    if (total > 0 && total + 1e-6 < _chitEntries[idx].paidAmount) {
      return 'Target amount cannot be less than collected amount';
    }

    final existing = _chitEntries[idx];
    final repaymentsCopy =
        existing.repayments.map((e) => Map<String, dynamic>.from(e)).toList();

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final path = '${AppConfig.chitBasePath}/${Uri.encodeComponent(tid)}';
        final payload = <String, dynamic>{
          'customerName': name,
          'customer_name': name,
          'phoneNumber': phone,
          'phone_number': phone,
          'totalAmount': apiTotalAmount,
          'total_amount': apiTotalAmount,
        };
        final m = existing.monthlyAmount;
        if (m != null && m > 0) {
          payload['monthlyAmount'] = m;
          payload['monthly_amount'] = m;
        }
        final res = await http.put(
          _apiUri(path),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        await refreshChitFromServer(tid);
        final j = _chitEntries.indexWhere((c) => c.id == tid);
        if (j >= 0) {
          final e = _chitEntries[j];
          _chitEntries[j] = ChitEntry(
            id: e.id,
            customerName: name,
            customerPhone: phone,
            totalAmount: total,
            paidAmount: e.paidAmount,
            monthlyAmount: e.monthlyAmount,
            repayments:
                e.repayments.map((x) => Map<String, dynamic>.from(x)).toList(),
            createdAt: e.createdAt,
          );
          await _storage.saveChitEntries(_chitEntries);
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _chitEntries[idx] = ChitEntry(
      id: existing.id,
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      paidAmount: existing.paidAmount,
      monthlyAmount: existing.monthlyAmount,
      repayments: repaymentsCopy,
      createdAt: existing.createdAt,
    );
    await _storage.saveChitEntries(_chitEntries);
    notifyListeners();
    return null;
  }

  /// DELETE /api/chit/:id
  Future<String?> deleteChitEntry(String chitId) async {
    final tid = chitId.trim();
    if (tid.isEmpty) return 'Invalid chit';
    final idx = _chitEntries.indexWhere((c) => c.id == tid);
    if (idx == -1) return 'Chit not found';
    var entry = _chitEntries[idx];
    final detailed = await _fetchSingleChit(tid);
    if (detailed != null) {
      entry = detailed;
    }
    final split = _repaymentSplitTotals(
      entry.repayments.map((e) => Map<String, dynamic>.from(e)).toList(),
    );
    final splitCash = split['cash'] ?? 0;
    final splitOnline = split['online'] ?? 0;
    final splitTotal = splitCash + splitOnline;
    if (entry.paidAmount > 0.01 &&
        (splitTotal - entry.paidAmount).abs() > 0.01) {
      return 'Cannot delete chit: payment split data is incomplete. Open chit details and sync full payment history first.';
    }

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final res = await http.delete(
          _apiUri('${AppConfig.chitBasePath}/${Uri.encodeComponent(tid)}'),
          headers: await _authHeaders(),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          if (res.statusCode != 404) {
            return _apiErrorMessage(_jsonMap(res.body));
          }
        }
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _chitEntries.removeWhere((c) => c.id == tid);
    await _storage.saveChitEntries(_chitEntries);
    await _reduceStoreBalancesForDelete(
      cashAmount: splitCash,
      onlineAmount: splitOnline,
    );
    notifyListeners();
    return null;
  }

  /// POST /api/chit/:id/payment (cash / online legs, same pattern as orders).
  Future<String?> addChitPayment(
    String chitId, {
    required double cashAmount,
    required double onlineAmount,
  }) async {
    final cash = cashAmount < 0 ? 0.0 : cashAmount;
    final online = onlineAmount < 0 ? 0.0 : onlineAmount;
    final amount = cash + online;
    if (amount <= 0) return 'Enter a payment amount';
    final idx = _chitEntries.indexWhere((c) => c.id == chitId);
    if (idx == -1) return 'Chit not found';
    final prevPaid = _chitEntries[idx].paidAmount;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        var snapName = _chitEntries[idx].customerName.trim();
        var snapPhone = _chitEntries[idx].customerPhone.trim();
        final fresh = await _fetchSingleChit(chitId);
        if (fresh != null) {
          final n = fresh.customerName.trim();
          final p = fresh.customerPhone.trim();
          if (n.isNotEmpty) snapName = n;
          snapPhone = p;
        }
        if (snapName.isEmpty) snapName = 'Customer';

        Future<String?> postPay(double part, String type) async {
          if (part <= 0) return null;
          final uri = _chitPaymentUriWithQuery(
            chitId,
            snapName,
            snapPhone,
            part,
            type,
          );
          final res = await http.post(
            uri,
            headers: await _authHeaders(),
            body: jsonEncode(_chitPaymentJsonBody(
              chitId: chitId,
              paymentAmount: part,
              paymentType: type,
              cashAmount: type == 'cash' ? part : 0.0,
              onlineAmount: type == 'online' ? part : 0.0,
              customerName: snapName,
              phoneNumber: snapPhone,
            )),
          );
          final body = _jsonMap(res.body);
          if (res.statusCode < 200 || res.statusCode >= 300) {
            return _apiErrorMessage(body);
          }
          return null;
        }

        final e1 = await postPay(cash, 'cash');
        if (e1 != null) return e1;
        final e2 = await postPay(online, 'online');
        if (e2 != null) return e2;

        final snapCustomer = snapName;
        await refreshChitFromServer(chitId);
        final j = _chitEntries.indexWhere((c) => c.id == chitId);
        if (j >= 0) {
          final now = _chitEntries[j];
          final expectedPaid = prevPaid + amount;
          if (now.paidAmount + 1e-6 < expectedPaid) {
            now.paidAmount = expectedPaid;
            if (now.repayments.isEmpty) {
              now.repayments.insert(0, {
                'amount': amount,
                'cash': cash,
                'online': online,
                'paidAt': DateTime.now().toIso8601String(),
              });
            }
          }
        }
        await _storage.saveChitEntries(_chitEntries);
        await _recordChitPaymentSale(
          amount: amount,
          cashAmount: cash,
          onlineAmount: online,
          customerName: snapCustomer,
        );
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _chitEntries[idx].paidAmount += amount;
    _chitEntries[idx].repayments.insert(0, {
      'amount': amount,
      'cash': cash,
      'online': online,
      'paidAt': DateTime.now().toIso8601String(),
    });
    await _storage.saveChitEntries(_chitEntries);
    await _recordChitPaymentSale(
      amount: amount,
      cashAmount: cash,
      onlineAmount: online,
      customerName: _chitEntries[idx].customerName,
    );
    notifyListeners();
    return null;
  }

  Future<void> _recordChitPaymentSale({
    required double amount,
    required double cashAmount,
    required double onlineAmount,
    required String customerName,
  }) async {
    final txn = AppTransaction(
      id: _uuid.v4(),
      type: TransactionType.sale,
      amount: amount,
      description: 'Chit Payment ($customerName)',
      categoryId: 'sale',
      date: DateTime.now(),
      createdAt: DateTime.now(),
      productType: 'other',
      customProductName: 'Chit',
      cashAmount: cashAmount,
      onlineAmount: onlineAmount,
    );
    _transactions.insert(0, txn);
    await _storage.saveTransactions(_transactions);
  }

  // ---- Old balance ----
  Future<String?> addOldBalanceEntry({
    required String customerName,
    required String customerPhone,
    required double amount,
    double cashAmount = 0,
    double onlineAmount = 0,
  }) async {
    final name = customerName.trim();
    final phone = customerPhone.trim();
    final total = amount < 0 ? 0.0 : amount;
    final cashPart = cashAmount < 0 ? 0.0 : cashAmount;
    final onlinePart = onlineAmount < 0 ? 0.0 : onlineAmount;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        if (name.isEmpty) return 'Enter customer name';
        if (phone.isEmpty) return 'Enter phone number';
        if (total <= 0) return 'Enter amount greater than 0';
        final payload = <String, dynamic>{
          'customerName': name,
          'customer_name': name,
          'phoneNumber': phone,
          'phone_number': phone,
          'totalAmount': total,
          'total_amount': total,
        };
        final res = await http.post(
          _apiUri(AppConfig.oldBalanceBasePath),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        String serverId = '';
        final data = body['data'];
        if (data is Map) {
          final cid =
              data['oldBalanceId'] ?? data['id'] ?? data['old_balance_id'];
          if (cid != null) serverId = cid.toString().trim();
        }
        if (serverId.isEmpty) {
          await fetchOldBalances();
        } else {
          final entry = OldBalanceEntry(
            id: serverId,
            customerName: name,
            customerPhone: phone,
            totalAmount: total,
            initialCashAmount: cashPart,
            initialOnlineAmount: onlinePart,
            paidAmount: 0,
            repayments: [],
            createdAt: DateTime.now(),
          );
          _oldBalanceEntries.removeWhere((c) => c.id == serverId);
          _oldBalanceEntries.insert(0, entry);
          await _storage.saveOldBalanceEntries(_oldBalanceEntries);
        }
        if (cashPart > 0 || onlinePart > 0) {
          final nextCash = cashBalance + cashPart;
          final nextOnline = onlineBalance + onlinePart;
          await setCashBalanceTarget(nextCash);
          await setOnlineBalanceTarget(nextOnline);
          await syncStoreBalanceToApi(
            cashAmount: nextCash,
            onlineAmount: nextOnline,
          );
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    final entry = OldBalanceEntry(
      id: _uuid.v4(),
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      initialCashAmount: cashPart,
      initialOnlineAmount: onlinePart,
      paidAmount: 0,
      repayments: [],
      createdAt: DateTime.now(),
    );
    _oldBalanceEntries.insert(0, entry);
    await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    if (cashPart > 0 || onlinePart > 0) {
      final nextCash = cashBalance + cashPart;
      final nextOnline = onlineBalance + onlinePart;
      await setCashBalanceTarget(nextCash);
      await setOnlineBalanceTarget(nextOnline);
    }
    notifyListeners();
    return null;
  }

  Future<String?> updateOldBalanceEntry(
    String oldBalanceId, {
    required String customerName,
    required String customerPhone,
    required double amount,
    double? cashAmount,
    double? onlineAmount,
  }) async {
    final tid = oldBalanceId.trim();
    if (tid.isEmpty) return 'Invalid record';
    final idx = _oldBalanceEntries.indexWhere((c) => c.id == tid);
    if (idx == -1) return 'Old balance not found';

    final name = customerName.trim();
    final phone = customerPhone.trim();
    final total = amount < 0 ? 0.0 : amount;
    if (name.isEmpty) return 'Enter customer name';
    if (phone.isEmpty) return 'Enter phone number';

    final existing = _oldBalanceEntries[idx];
    final repaymentsCopy =
        existing.repayments.map((e) => Map<String, dynamic>.from(e)).toList();
    final prevCash = existing.initialCashAmount < 0 ? 0.0 : existing.initialCashAmount;
    final prevOnline =
        existing.initialOnlineAmount < 0 ? 0.0 : existing.initialOnlineAmount;
    double cashPart = cashAmount == null ? prevCash : (cashAmount < 0 ? 0.0 : cashAmount);
    double onlinePart =
        onlineAmount == null ? prevOnline : (onlineAmount < 0 ? 0.0 : onlineAmount);
    if ((cashPart + onlinePart) <= 0.0001) {
      cashPart = total;
      onlinePart = 0.0;
    }
    final splitSum = cashPart + onlinePart;
    if ((splitSum - total).abs() > 0.01 && splitSum > 0.0001) {
      final ratio = total / splitSum;
      cashPart = cashPart * ratio;
      onlinePart = onlinePart * ratio;
    }
    final cashDelta = cashPart - prevCash;
    final onlineDelta = onlinePart - prevOnline;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final path =
            '${AppConfig.oldBalanceBasePath}/${Uri.encodeComponent(tid)}';
        final payload = <String, dynamic>{
          'customerName': name,
          'customer_name': name,
          'phoneNumber': phone,
          'phone_number': phone,
          'totalAmount': total,
          'total_amount': total,
          'cashAmount': cashPart,
          'cash_amount': cashPart,
          'onlineAmount': onlinePart,
          'online_amount': onlinePart,
          'initialCashAmount': cashPart,
          'initial_cash_amount': cashPart,
          'initialOnlineAmount': onlinePart,
          'initial_online_amount': onlinePart,
        };
        final res = await http.put(
          _apiUri(path),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return _apiErrorMessage(body);
        }
        await refreshOldBalanceFromServer(tid);
        final j = _oldBalanceEntries.indexWhere((c) => c.id == tid);
        if (j >= 0) {
          final e = _oldBalanceEntries[j];
          if (cashDelta.abs() > 0.0001 || onlineDelta.abs() > 0.0001) {
            final nextCash = (cashBalance + cashDelta) < 0 ? 0.0 : (cashBalance + cashDelta);
            final nextOnline =
                (onlineBalance + onlineDelta) < 0 ? 0.0 : (onlineBalance + onlineDelta);
            await setCashBalanceTarget(nextCash);
            await setOnlineBalanceTarget(nextOnline);
            await syncStoreBalanceToApi(
              cashAmount: nextCash,
              onlineAmount: nextOnline,
            );
          }
          _oldBalanceEntries[j] = OldBalanceEntry(
            id: e.id,
            customerName: name,
            customerPhone: phone,
            totalAmount: total,
            initialCashAmount: cashPart,
            initialOnlineAmount: onlinePart,
            paidAmount: e.paidAmount,
            repayments:
                e.repayments.map((x) => Map<String, dynamic>.from(x)).toList(),
            createdAt: e.createdAt,
          );
          await _storage.saveOldBalanceEntries(_oldBalanceEntries);
        }
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _oldBalanceEntries[idx] = OldBalanceEntry(
      id: existing.id,
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      initialCashAmount: cashPart,
      initialOnlineAmount: onlinePart,
      paidAmount: existing.paidAmount,
      repayments: repaymentsCopy,
      createdAt: existing.createdAt,
    );
    await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    if (cashDelta.abs() > 0.0001 || onlineDelta.abs() > 0.0001) {
      final nextCash = (cashBalance + cashDelta) < 0 ? 0.0 : (cashBalance + cashDelta);
      final nextOnline =
          (onlineBalance + onlineDelta) < 0 ? 0.0 : (onlineBalance + onlineDelta);
      await setCashBalanceTarget(nextCash);
      await setOnlineBalanceTarget(nextOnline);
    }
    notifyListeners();
    return null;
  }

  Future<String?> deleteOldBalanceEntry(String oldBalanceId) async {
    final tid = oldBalanceId.trim();
    if (tid.isEmpty) return 'Invalid record';
    final idx = _oldBalanceEntries.indexWhere((c) => c.id == tid);
    if (idx == -1) return 'Old balance not found';
    final entry = _oldBalanceEntries[idx];

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final res = await http.delete(
          _apiUri(
              '${AppConfig.oldBalanceBasePath}/${Uri.encodeComponent(tid)}'),
          headers: await _authHeaders(),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          if (res.statusCode != 404) {
            return _apiErrorMessage(_jsonMap(res.body));
          }
        }
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _oldBalanceEntries.removeWhere((c) => c.id == tid);
    await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    final split = _repaymentSplitTotals(
      entry.repayments.map((e) => Map<String, dynamic>.from(e)).toList(),
    );
    var initialCash = entry.initialCashAmount;
    var initialOnline = entry.initialOnlineAmount;
    if (initialCash <= 0 &&
        initialOnline <= 0 &&
        split['cash'] == 0 &&
        split['online'] == 0 &&
        entry.totalAmount > 0) {
      // Legacy local rows may not have stored split values; default to cash.
      initialCash = entry.totalAmount;
    }
    await _reduceStoreBalancesForDelete(
      cashAmount: initialCash + (split['cash'] ?? 0),
      onlineAmount: initialOnline + (split['online'] ?? 0),
    );
    notifyListeners();
    return null;
  }

  Future<String?> addOldBalancePayment(
    String oldBalanceId, {
    required double cashAmount,
    required double onlineAmount,
  }) async {
    final cash = cashAmount < 0 ? 0.0 : cashAmount;
    final online = onlineAmount < 0 ? 0.0 : onlineAmount;
    final amount = cash + online;
    if (amount <= 0) return 'Enter a payment amount';
    final idx = _oldBalanceEntries.indexWhere((c) => c.id == oldBalanceId);
    if (idx == -1) return 'Old balance not found';
    final prevPaid = _oldBalanceEntries[idx].paidAmount;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        var snapName = _oldBalanceEntries[idx].customerName.trim();
        var snapPhone = _oldBalanceEntries[idx].customerPhone.trim();
        final fresh = await _fetchSingleOldBalance(oldBalanceId);
        if (fresh != null) {
          final n = fresh.customerName.trim();
          final p = fresh.customerPhone.trim();
          if (n.isNotEmpty) snapName = n;
          snapPhone = p;
        }
        if (snapName.isEmpty) snapName = 'Customer';

        Future<String?> postPay(double part, String type) async {
          if (part <= 0) return null;
          final uri = _oldBalancePaymentUriWithQuery(
            oldBalanceId,
            snapName,
            snapPhone,
            part,
            type,
          );
          final res = await http.post(
            uri,
            headers: await _authHeaders(),
            body: jsonEncode(_oldBalancePaymentJsonBody(
              oldBalanceId: oldBalanceId,
              paymentAmount: part,
              paymentType: type,
              cashAmount: type == 'cash' ? part : 0.0,
              onlineAmount: type == 'online' ? part : 0.0,
              customerName: snapName,
              phoneNumber: snapPhone,
            )),
          );
          final body = _jsonMap(res.body);
          if (res.statusCode < 200 || res.statusCode >= 300) {
            return _apiErrorMessage(body);
          }
          return null;
        }

        final e1 = await postPay(cash, 'cash');
        if (e1 != null) return e1;
        final e2 = await postPay(online, 'online');
        if (e2 != null) return e2;

        final snapCustomer = snapName;
        await refreshOldBalanceFromServer(oldBalanceId);
        final j = _oldBalanceEntries.indexWhere((c) => c.id == oldBalanceId);
        if (j >= 0) {
          final now = _oldBalanceEntries[j];
          final expectedPaid = prevPaid + amount;
          if (now.paidAmount + 1e-6 < expectedPaid) {
            now.paidAmount = expectedPaid;
            if (now.repayments.isEmpty) {
              now.repayments.insert(0, {
                'amount': amount,
                'cash': cash,
                'online': online,
                'paidAt': DateTime.now().toIso8601String(),
              });
            }
          }
        }
        await _storage.saveOldBalanceEntries(_oldBalanceEntries);
        await _recordOldBalancePaymentSale(
          amount: amount,
          cashAmount: cash,
          onlineAmount: online,
          customerName: snapCustomer,
        );
        notifyListeners();
        return null;
      } catch (e) {
        return _friendlyNetworkError(e);
      }
    }

    _oldBalanceEntries[idx].paidAmount += amount;
    _oldBalanceEntries[idx].repayments.insert(0, {
      'amount': amount,
      'cash': cash,
      'online': online,
      'paidAt': DateTime.now().toIso8601String(),
    });
    await _storage.saveOldBalanceEntries(_oldBalanceEntries);
    await _recordOldBalancePaymentSale(
      amount: amount,
      cashAmount: cash,
      onlineAmount: online,
      customerName: _oldBalanceEntries[idx].customerName,
    );
    notifyListeners();
    return null;
  }

  Future<void> _recordOldBalancePaymentSale({
    required double amount,
    required double cashAmount,
    required double onlineAmount,
    required String customerName,
  }) async {
    final txn = AppTransaction(
      id: _uuid.v4(),
      type: TransactionType.sale,
      amount: amount,
      description: 'Old Balance Payment ($customerName)',
      categoryId: 'sale',
      date: DateTime.now(),
      createdAt: DateTime.now(),
      productType: 'other',
      customProductName: 'Old Balance',
      cashAmount: cashAmount,
      onlineAmount: onlineAmount,
    );
    _transactions.insert(0, txn);
    await _storage.saveTransactions(_transactions);
  }

  // ---- Add Expense ----
  Future<bool> addExpense({
    required double amount,
    required String description,
    required String categoryId,
    required DateTime date,
    required String payMethod, // cash | online
    String? rawMaterialParty,
  }) async {
    _lastApiError = null;
    if (payMethod == 'online') {
      if (amount > onlineBalance) return false;
    } else {
      if (amount > cashBalance) return false;
    }

    final tok = await _storage.getAuthToken();
    final apiCat = categoryId.startsWith('ec_')
        ? int.tryParse(categoryId.substring(3))
        : null;

    if (tok != null && tok.trim().isNotEmpty && apiCat != null && apiCat >= 1) {
      try {
        final payload = <String, dynamic>{
          'expenseCategoryId': apiCat,
          'payFrom': payMethod,
          'amount': amount,
          'expenseDate': date.toIso8601String(),
          'description': description,
        };
        final rp = rawMaterialParty?.trim();
        if (rp != null && rp.isNotEmpty) {
          payload['rawMaterialParty'] = rp;
        }
        final res = await http.post(
          _apiUri(AppConfig.expensesBasePath),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          _lastApiError = _apiErrorMessage(body);
          return false;
        }
        String eid = '';
        final data = body['data'];
        if (data is Map) {
          final v = data['expenseId'] ?? data['id'];
          if (v != null) eid = v.toString().trim();
        }
        if (eid.isEmpty) {
          await fetchExpenses();
          notifyListeners();
          return true;
        }
        final txn = AppTransaction(
          id: 'api_exp:$eid',
          type: TransactionType.expense,
          amount: amount,
          description: description,
          categoryId: categoryId,
          date: date,
          createdAt: DateTime.now(),
          expensePayMethod: payMethod,
        );
        _transactions = [
          txn,
          ..._transactions.where((t) => t.id != txn.id),
        ];
        await _storage.saveTransactions(_transactions);
        notifyListeners();
        return true;
      } catch (e) {
        _lastApiError = _friendlyNetworkError(e);
        return false;
      }
    }

    final txn = AppTransaction(
      id: _uuid.v4(),
      type: TransactionType.expense,
      amount: amount,
      description: description,
      categoryId: categoryId,
      date: date,
      createdAt: DateTime.now(),
      expensePayMethod: payMethod,
    );
    _transactions.insert(0, txn);
    await _storage.saveTransactions(_transactions);
    notifyListeners();
    return true;
  }

  Future<String?> updateExpenseTransaction({
    required String txnId,
    required double amount,
    required String description,
    required String categoryId,
    required DateTime date,
    required String payMethod, // cash | online
    String? rawMaterialParty,
  }) async {
    _lastApiError = null;
    final idx = _transactions.indexWhere((t) => t.id == txnId);
    if (idx == -1) return 'Expense not found';
    final current = _transactions[idx];
    if (!current.isExpense) return 'Only expenses can be edited';

    final normalizedPay = payMethod == 'online' ? 'online' : 'cash';
    final adjustedCashBalance = cashBalance +
        ((current.expensePayMethod ?? 'cash') == 'cash' ? current.amount : 0);
    final adjustedOnlineBalance = onlineBalance +
        ((current.expensePayMethod ?? 'cash') == 'online' ? current.amount : 0);
    if (normalizedPay == 'online') {
      if (amount > adjustedOnlineBalance) {
        return 'Insufficient online balance';
      }
    } else {
      if (amount > adjustedCashBalance) {
        return 'Insufficient cash balance';
      }
    }

    if (txnId.startsWith('api_exp:')) {
      final tok = await _storage.getAuthToken();
      final nid = txnId.substring('api_exp:'.length).trim();
      final apiCat = categoryId.startsWith('ec_')
          ? int.tryParse(categoryId.substring(3))
          : null;
      if (tok == null || tok.trim().isEmpty) {
        return 'Login required to update this expense';
      }
      if (nid.isEmpty) return 'Invalid expense id';
      if (apiCat == null || apiCat < 1) {
        return 'Please choose a synced expense category';
      }
      try {
        final payload = <String, dynamic>{
          'expenseCategoryId': apiCat,
          'payFrom': normalizedPay,
          'amount': amount,
          'expenseDate': date.toIso8601String(),
          'description': description,
        };
        final rp = rawMaterialParty?.trim();
        if (rp != null && rp.isNotEmpty) {
          payload['rawMaterialParty'] = rp;
        }
        final res = await http.put(
          _apiUri('${AppConfig.expensesBasePath}/${Uri.encodeComponent(nid)}'),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final err = _apiErrorMessage(body);
          _lastApiError = err;
          return err;
        }
      } catch (e) {
        final err = _friendlyNetworkError(e);
        _lastApiError = err;
        return err;
      }
    }

    _transactions[idx] = AppTransaction(
      id: current.id,
      type: current.type,
      amount: amount,
      description: description,
      categoryId: categoryId,
      date: date,
      createdAt: current.createdAt,
      productType: current.productType,
      weightGrams: current.weightGrams,
      customProductName: current.customProductName,
      metalType: current.metalType,
      cashAmount: current.cashAmount,
      onlineAmount: current.onlineAmount,
      remainingAmount: current.remainingAmount,
      remainingPayments: current.remainingPayments,
      billNo: current.billNo,
      saleLines: current.saleLines,
      customerName: current.customerName,
      customerPhone: current.customerPhone,
      oldGoldWeight: current.oldGoldWeight,
      oldGoldAmount: current.oldGoldAmount,
      oldSilverWeight: current.oldSilverWeight,
      oldSilverAmount: current.oldSilverAmount,
      expensePayMethod: normalizedPay,
    );
    await _storage.saveTransactions(_transactions);
    notifyListeners();
    return null;
  }

  // ---- Delete ----
  Future<String?> deleteTransaction(String id) async {
    _lastApiError = null;
    final idx = _transactions.indexWhere((t) => t.id == id);
    if (idx == -1) return 'Transaction not found';
    final removed = _transactions[idx];

    if (id.startsWith('api_sale:')) {
      final nid = id.substring('api_sale:'.length);
      final tok = await _storage.getAuthToken();
      if (tok != null && tok.trim().isNotEmpty && nid.isNotEmpty) {
        try {
          final res = await http.delete(
            _apiUri('${AppConfig.salesBasePath}/${Uri.encodeComponent(nid)}'),
            headers: await _authHeaders(),
          );
          final body = _jsonMap(res.body);
          if (res.statusCode < 200 || res.statusCode >= 300) {
            final err = _apiErrorMessage(body);
            _lastApiError = err;
            return err;
          }
        } catch (e) {
          final err = _friendlyNetworkError(e);
          _lastApiError = err;
          return err;
        }
      }
    }
    if (id.startsWith('api_exp:')) {
      final nid = id.substring('api_exp:'.length);
      final tok = await _storage.getAuthToken();
      if (tok != null && tok.trim().isNotEmpty && nid.isNotEmpty) {
        try {
          final res = await http.delete(
            _apiUri(
                '${AppConfig.expensesBasePath}/${Uri.encodeComponent(nid)}'),
            headers: await _authHeaders(),
          );
          final body = _jsonMap(res.body);
          if (res.statusCode < 200 || res.statusCode >= 300) {
            final err = _apiErrorMessage(body);
            _lastApiError = err;
            return err;
          }
        } catch (e) {
          final err = _friendlyNetworkError(e);
          _lastApiError = err;
          return err;
        }
      }
    }
    _transactions.removeAt(idx);
    await _storage.saveTransactions(_transactions);

    // Server DELETE may not reduce store_balance; push ledger-derived totals so cash/online match.
    final tokSync = await _storage.getAuthToken();
    if (tokSync != null &&
        tokSync.trim().isNotEmpty &&
        (removed.isSale || removed.isExpense)) {
      await syncStoreBalanceToApi(
        cashAmount: cashBalance,
        onlineAmount: onlineBalance,
      );
    }

    notifyListeners();
    return null;
  }

  Future<String?> updateSaleTransaction({
    required String txnId,
    double? amount,
    String? customerName,
    String? phoneNumber,
    String? metalType,
    String? productType,
    double? weightGrams,
    String? description,
    DateTime? date,
    double? cashAmount,
    double? onlineAmount,
    double? remainingAmount,
    String? billNo,
    List<SaleLineItem>? saleLines,
    String? customProductName,
    double? oldGoldWeight,
    double? oldGoldAmount,
    double? oldSilverWeight,
    double? oldSilverAmount,
  }) async {
    final idx = _transactions.indexWhere((t) => t.id == txnId);
    if (idx == -1) return 'Sale not found';
    final t = _transactions[idx];
    if (!t.isSale) return 'Only sales can be edited';

    String? b = billNo?.trim();
    if (b != null && b.isEmpty) b = null;

    final updated = AppTransaction(
      id: t.id,
      type: t.type,
      amount: amount ?? t.amount,
      description: description ?? t.description,
      categoryId: t.categoryId,
      date: date ?? t.date,
      createdAt: t.createdAt,
      productType: productType ?? t.productType,
      weightGrams: weightGrams ?? t.weightGrams,
      customProductName: customProductName ?? t.customProductName,
      metalType: metalType ?? t.metalType,
      cashAmount: cashAmount ?? t.cashAmount,
      onlineAmount: onlineAmount ?? t.onlineAmount,
      remainingAmount: remainingAmount,
      remainingPayments: t.remainingPayments,
      billNo: b,
      saleLines: saleLines ?? t.saleLines,
      customerName: customerName ?? t.customerName,
      customerPhone: phoneNumber ?? t.customerPhone,
      oldGoldWeight: oldGoldWeight ?? t.oldGoldWeight,
      oldGoldAmount: oldGoldAmount ?? t.oldGoldAmount,
      oldSilverWeight: oldSilverWeight ?? t.oldSilverWeight,
      oldSilverAmount: oldSilverAmount ?? t.oldSilverAmount,
      expensePayMethod: t.expensePayMethod,
    );
    final prevCash = t.cashAmount ??
        ((t.onlineAmount != null || t.remainingAmount != null)
            ? 0.0
            : t.amount);
    final prevOnline = t.onlineAmount ?? 0.0;
    final nextCash = updated.cashAmount ??
        ((updated.onlineAmount != null || updated.remainingAmount != null)
            ? 0.0
            : updated.amount);
    final nextOnline = updated.onlineAmount ?? 0.0;
    final splitChanged = (prevCash - nextCash).abs() > 0.009 ||
        (prevOnline - nextOnline).abs() > 0.009;

    if (txnId.startsWith('api_sale:')) {
      final tok = await _storage.getAuthToken();
      if (tok != null && tok.trim().isNotEmpty) {
        final linesPayload =
            (updated.saleLines ?? const <SaleLineItem>[]).map((l) {
          return {
            'productType': _saleLineProductTypeForApi(l.productKey, l),
            'product_type': _saleLineProductTypeForApi(l.productKey, l),
            'productName': l.label,
            'product_name': l.label,
            'label': l.label,
            'metalType': l.metalType,
            'metal_type': l.metalType,
            'weight': l.weightGrams ?? 0,
            'weightGrams': l.weightGrams ?? 0,
            'weight_grams': l.weightGrams ?? 0,
            'amount': l.amount,
            'productAmount': l.amount,
            'product_amount': l.amount,
          };
        }).toList();
        final cn = (customerName ?? '').trim().isEmpty
            ? 'Customer'
            : customerName!.trim();
        final ph = (phoneNumber ?? '').trim();
        final cashVal = updated.cashAmount ?? 0;
        final onlineVal = updated.onlineAmount ?? 0;
        final paymentRows = <Map<String, dynamic>>[
          if (cashVal > 0)
            {
              'paymentType': 'cash',
              'payment_type': 'cash',
              'amount': cashVal,
              'cash': cashVal,
              'cashAmount': cashVal,
              'cash_amount': cashVal,
            },
          if (onlineVal > 0)
            {
              'paymentType': 'online',
              'payment_type': 'online',
              'amount': onlineVal,
              'online': onlineVal,
              'onlineAmount': onlineVal,
              'online_amount': onlineVal,
            },
        ];
        final payload = <String, dynamic>{
          'billNo': b,
          'bill_no': b,
          'customerName': cn,
          'customer_name': cn,
          'phoneNumber': ph,
          'phone_number': ph,
          'overallAmount': updated.amount,
          'overall_amount': updated.amount,
          'cashPayment': cashVal,
          'cash_payment': cashVal,
          'cash': cashVal,
          'cashAmount': cashVal,
          'cash_amount': cashVal,
          'onlinePayment': onlineVal,
          'online_payment': onlineVal,
          'online': onlineVal,
          'onlineAmount': onlineVal,
          'online_amount': onlineVal,
          'remainingAmount': updated.remainingAmount ?? 0,
          'remaining_amount': updated.remainingAmount ?? 0,
          'oldGoldWeight': updated.oldGoldWeight ?? 0,
          'old_gold_weight': updated.oldGoldWeight ?? 0,
          'oldGoldAmount': updated.oldGoldAmount ?? 0,
          'old_gold_amount': updated.oldGoldAmount ?? 0,
          'oldSilverWeight': updated.oldSilverWeight ?? 0,
          'old_silver_weight': updated.oldSilverWeight ?? 0,
          'oldSilverAmount': updated.oldSilverAmount ?? 0,
          'old_silver_amount': updated.oldSilverAmount ?? 0,
          'notes': updated.description,
          'saleDate': _saleDateIso(updated.date),
          'sale_date': _saleDateIso(updated.date),
          'products': linesPayload,
          'sale_products': linesPayload,
          'sales_products': linesPayload,
          'items': linesPayload,
          'payments': paymentRows,
          'paymentHistory': paymentRows,
          'payment_history': paymentRows,
        };
        final res = await http.put(
          _apiUri(
              '${AppConfig.salesBasePath}/${Uri.encodeComponent(_saleNumericIdForApi(txnId))}'),
          headers: await _authHeaders(),
          body: jsonEncode(payload),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          final body = _jsonMap(res.body);
          return _apiErrorMessage(body);
        }
      }
    }

    _transactions[idx] = updated;
    await _storage.saveTransactions(_transactions);

    // Keep server store cash/online aligned when sale split is edited.
    if (txnId.startsWith('api_sale:') && splitChanged) {
      final syncErr = await syncStoreBalanceToApi(
        cashAmount: cashBalance,
        onlineAmount: onlineBalance,
      );
      if (syncErr != null) {
        _lastApiError = syncErr;
      }
    }

    notifyListeners();
    return null;
  }

  // ---- Remaining payments (partial) ----
  /// [remainingAmount] > 0 = customer still owes (receive cash/online).
  /// [remainingAmount] < 0 = shop owes customer refund (give cash/online; reduces balances).
  Future<bool> receiveRemainingPayment(
    String txnId, {
    double cashAmount = 0,
    double onlineAmount = 0,
  }) async {
    if (cashAmount < 0 || onlineAmount < 0) return false;
    final pay = cashAmount + onlineAmount;
    if (pay <= 0) return false;

    final idx = _transactions.indexWhere((t) => t.id == txnId);
    if (idx == -1) return false;
    final t = _transactions[idx];
    if (!t.isSale) return false;
    final remaining = t.remainingAmount ?? 0;
    if (remaining.abs() < 0.01) return false;

    final authTok = await _storage.getAuthToken();
    if (authTok == null || authTok.trim().isEmpty) return false;

    final existingCash = t.cashAmount ??
        ((t.onlineAmount != null || t.remainingAmount != null)
            ? 0.0
            : t.amount);
    final existingOnline = t.onlineAmount ?? 0.0;

    late final double newRemaining;
    late final double cashDelta;
    late final double onlineDelta;
    final String kind;

    if (remaining > 0) {
      if (pay - remaining > 0.01) return false;
      newRemaining = remaining - pay;
      cashDelta = cashAmount;
      onlineDelta = onlineAmount;
      kind = 'receive';
    } else {
      final owed = -remaining;
      if (pay - owed > 0.01) return false;
      newRemaining = remaining + pay;
      cashDelta = -cashAmount;
      onlineDelta = -onlineAmount;
      kind = 'give';
    }

    final payments = [
      ...(t.remainingPayments ?? const <Map<String, dynamic>>[]),
      <String, dynamic>{
        'paidAt': DateTime.now().toIso8601String(),
        'cash': cashAmount,
        'online': onlineAmount,
        'kind': kind,
      },
    ];

    final updated = AppTransaction(
      id: t.id,
      type: t.type,
      amount: t.amount,
      description: t.description,
      categoryId: t.categoryId,
      date: t.date,
      createdAt: t.createdAt,
      productType: t.productType,
      weightGrams: t.weightGrams,
      customProductName: t.customProductName,
      metalType: t.metalType,
      cashAmount: existingCash + cashDelta,
      onlineAmount: existingOnline + onlineDelta,
      remainingAmount: newRemaining.abs() > 0.01 ? newRemaining : null,
      remainingPayments: payments,
      billNo: t.billNo,
      saleLines: t.saleLines,
      customerName: t.customerName,
      customerPhone: t.customerPhone,
      oldGoldWeight: t.oldGoldWeight,
      oldGoldAmount: t.oldGoldAmount,
      oldSilverWeight: t.oldSilverWeight,
      oldSilverAmount: t.oldSilverAmount,
      expensePayMethod: t.expensePayMethod,
    );

    // Only POST for rows synced with the server (`api_sale:<id>`). Local-only sale ids have no endpoint.
    if (txnId.startsWith('api_sale:')) {
      try {
        final amountForApi = cashAmount + onlineAmount;
        // Backend validators often expect `paymentType` as cash | online (not only paymentMethod).
        final payMethodForApi = onlineAmount > 0 && cashAmount <= 0
            ? 'online'
            : (cashAmount > 0 && onlineAmount <= 0 ? 'cash' : 'mixed');
        final paymentTypeStrict = onlineAmount > 0 && cashAmount <= 0
            ? 'online'
            : (cashAmount > 0 && onlineAmount <= 0
                ? 'cash'
                : (cashAmount >= onlineAmount ? 'cash' : 'online'));
        final apiRes = await http.post(
          _apiUri(
              '${AppConfig.salesBasePath}/${Uri.encodeComponent(_saleNumericIdForApi(txnId))}/payment'),
          headers: await _authHeaders(),
          body: jsonEncode({
            'paymentAmount': amountForApi,
            'payment_amount': amountForApi,
            'paymentMethod': payMethodForApi,
            'payment_method': payMethodForApi,
            'paymentType': paymentTypeStrict,
            'payment_type': paymentTypeStrict,
            'cashAmount': cashAmount,
            'cash_amount': cashAmount,
            'onlineAmount': onlineAmount,
            'online_amount': onlineAmount,
          }),
        );
        if (apiRes.statusCode < 200 || apiRes.statusCode >= 300) {
          _lastApiError = _apiErrorMessage(_jsonMap(apiRes.body));
          return false;
        }
      } catch (_) {
        _lastApiError = 'Network/API error while recording payment';
        return false;
      }
    }

    _transactions[idx] = updated;
    await _storage.saveTransactions(_transactions);
    notifyListeners();
    return true;
  }

  String _colorValueToApiHex(int colorValue) {
    final rgb = colorValue & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  // ---- Custom Categories ----
  /// Returns new category id, or null if duplicate / failed.
  Future<String?> addCustomCategory({
    required String name,
    required String emoji,
    required int colorValue,
  }) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    final exists =
        ExpenseCategory.all.any((c) => c.name.toLowerCase() == n.toLowerCase());
    if (exists) return null;

    final tok = await _storage.getAuthToken();
    if (tok != null && tok.trim().isNotEmpty) {
      try {
        final res = await http.post(
          _apiUri(AppConfig.expenseCategoriesBasePath),
          headers: await _authHeaders(),
          body: jsonEncode({
            'categoryName': n,
            'category_name': n,
            'emojiCode': emoji,
            'emoji_code': emoji,
            'colorCode': _colorValueToApiHex(colorValue),
            'color_code': _colorValueToApiHex(colorValue),
          }),
        );
        final body = _jsonMap(res.body);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          _lastApiError = _apiErrorMessage(body);
          return null;
        }
        String cid = '';
        final data = body['data'];
        if (data is Map) {
          final v = data['categoryId'] ?? data['id'];
          if (v != null) cid = v.toString().trim();
        }
        await fetchExpenseCategories();
        if (cid.isNotEmpty) {
          return 'ec_$cid';
        }
        for (final c in ExpenseCategory.all) {
          if (c.name.toLowerCase() == n.toLowerCase()) return c.id;
        }
        return null;
      } catch (e) {
        _lastApiError = _friendlyNetworkError(e);
        return null;
      }
    }

    final cat = ExpenseCategory(
      id: 'custom_${_uuid.v4().substring(0, 8)}',
      name: n,
      emoji: emoji,
      colorValue: colorValue,
      isCustom: true,
    );
    _customCategories.add(cat);
    _rebuildCategoryList();
    await _storage.saveCustomCategories(_customCategories);
    notifyListeners();
    return cat.id;
  }

  Future<void> deleteCustomCategory(String id) async {
    if (id.startsWith('ec_')) {
      final nid = int.tryParse(id.substring(3));
      final tok = await _storage.getAuthToken();
      if (nid != null && tok != null && tok.trim().isNotEmpty) {
        try {
          await http.delete(
            _apiUri(
                '${AppConfig.expenseCategoriesBasePath}/${Uri.encodeComponent('$nid')}'),
            headers: await _authHeaders(),
          );
        } catch (_) {}
      }
      await fetchExpenseCategories();
    } else {
      _customCategories.removeWhere((c) => c.id == id);
      await _storage.saveCustomCategories(_customCategories);
      _rebuildCategoryList();
    }
    notifyListeners();
  }

  // ---- Filtered ----
  List<AppTransaction> getFiltered({
    required DateTime from,
    required DateTime to,
    String? categoryId,
  }) {
    final fromDay = DateTime(from.year, from.month, from.day);
    final toDay = DateTime(to.year, to.month, to.day, 23, 59, 59);
    return _transactions.where((t) {
      final inRange = !t.date.isBefore(fromDay) && !t.date.isAfter(toDay);
      if (!inRange) return false;
      if (categoryId != null && categoryId != 'all') {
        if (t.isSale && categoryId != 'sale') return false;
        if (t.isExpense && t.categoryId != categoryId) return false;
        if (t.isSale && categoryId == 'sale') return true;
      }
      return true;
    }).toList();
  }

  // ---- Category totals ----
  Map<String, double> getCategoryTotals({DateTime? from, DateTime? to}) {
    final expenses = _transactions.where((t) {
      if (!t.isExpense) return false;
      if (from != null && t.date.isBefore(from)) return false;
      if (to != null && t.date.isAfter(to)) return false;
      return true;
    });
    final Map<String, double> result = {};
    for (final t in expenses) {
      result[t.categoryId] = (result[t.categoryId] ?? 0) + t.amount;
    }
    return result;
  }

  // ---- Monthly trend ----
  List<Map<String, dynamic>> getMonthlyTrend() {
    final now = DateTime.now();
    return List.generate(6, (i) {
      final month = DateTime(now.year, now.month - (5 - i), 1);
      final nextMonth = DateTime(month.year, month.month + 1, 1);
      final txns = _transactions
          .where((t) => !t.date.isBefore(month) && t.date.isBefore(nextMonth));
      double sales = 0, exps = 0;
      for (final t in txns) {
        if (t.isSale) sales += t.amount;
        if (t.isExpense) exps += t.amount;
      }
      return {'month': month, 'deposits': sales, 'expenses': exps};
    });
  }
}
