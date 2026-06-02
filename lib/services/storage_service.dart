// lib/services/storage_service.dart

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/transaction_model.dart';
import '../models/customer_order.dart';
import '../models/chit_entry.dart';
import '../models/old_balance_entry.dart';

class StorageService {
  static const _txnKey   = 'transactions_v1';
  static const _userKey  = 'auth_user';
  static const _tokenKey = 'auth_token';
  static const _themeKey = 'is_dark_mode';
  static const _catKey   = 'custom_categories_v1';
  static const _ordKey   = 'customer_orders_v1';
  static const _chitKey   = 'chit_entries_v1';
  static const _oldBalKey = 'old_balance_entries_v1';
  static const _cashAdjKey = 'balance_adj_cash_v1';
  static const _onlineAdjKey = 'balance_adj_online_v1';
  static const _goldSpotKey = 'spot_gold_price_per_g_v1';
  static const _silverSpotKey = 'spot_silver_price_per_g_v1';
  static const _spotHistKey = 'spot_rate_history_v1';
  static const _rawMaterialPartiesKey = 'raw_material_parties_v1';
  static const _selfTransferKey = 'self_balance_transfers_v1';

  // ---- Auth ----
  /// True only when both display user and JWT exist (matches backend authenticate()).
  Future<bool> checkLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final user = prefs.getString(_userKey);
    final token = prefs.getString(_tokenKey);
    final tokenOk = token != null && token.trim().isNotEmpty;

    if (user != null && !tokenOk) {
      await logout();
      return false;
    }
    if (user == null && token != null) {
      await logout();
      return false;
    }
    return user != null && tokenOk;
  }

  Future<void> saveLogin(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, username);
  }

  Future<void> saveAuthToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  Future<String?> getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  Future<String?> getLoggedInUser() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_userKey);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_tokenKey);
  }

  // ---- Theme ----
  Future<bool> loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_themeKey) ?? true;
  }

  Future<void> saveTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themeKey, isDark);
  }

  // ---- Transactions ----
  Future<List<AppTransaction>> loadTransactions() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_txnKey);
    if (str == null || str.isEmpty) return [];
    try {
      return AppTransaction.decodeList(str);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveTransactions(List<AppTransaction> txns) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_txnKey, AppTransaction.encodeList(txns));
  }

  // ---- Custom Categories ----
  Future<List<ExpenseCategory>> loadCustomCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_catKey);
    if (str == null || str.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(str);
      return list.map((e) => ExpenseCategory.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCustomCategories(List<ExpenseCategory> cats) async {
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(cats.map((c) => c.toJson()).toList());
    await prefs.setString(_catKey, json);
  }

  // ---- Customer Orders ----
  Future<List<CustomerOrder>> loadOrders() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_ordKey);
    if (str == null || str.isEmpty) return [];
    try {
      return CustomerOrder.decodeList(str);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveOrders(List<CustomerOrder> orders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ordKey, CustomerOrder.encodeList(orders));
  }

  // ---- Chit Entries ----
  Future<List<ChitEntry>> loadChitEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_chitKey);
    if (str == null || str.isEmpty) return [];
    try {
      return ChitEntry.decodeList(str);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveChitEntries(List<ChitEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chitKey, ChitEntry.encodeList(entries));
  }

  Future<List<OldBalanceEntry>> loadOldBalanceEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_oldBalKey);
    if (str == null || str.isEmpty) return [];
    try {
      return OldBalanceEntry.decodeList(str);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveOldBalanceEntries(List<OldBalanceEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_oldBalKey, OldBalanceEntry.encodeList(entries));
  }

  Future<double> loadCashBalanceAdjustment() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_cashAdjKey) ?? 0;
  }

  Future<void> saveCashBalanceAdjustment(double v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_cashAdjKey, v);
  }

  Future<double> loadOnlineBalanceAdjustment() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_onlineAdjKey) ?? 0;
  }

  Future<void> saveOnlineBalanceAdjustment(double v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_onlineAdjKey, v);
  }

  Future<double> loadGoldSpotPricePerGram() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_goldSpotKey) ?? 0;
  }

  Future<void> saveGoldSpotPricePerGram(double v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_goldSpotKey, v);
  }

  Future<double> loadSilverSpotPricePerGram() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_silverSpotKey) ?? 0;
  }

  Future<void> saveSilverSpotPricePerGram(double v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_silverSpotKey, v);
  }

  // ---- Spot rate history ----
  Future<List<Map<String, dynamic>>> loadSpotRateHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_spotHistKey);
    if (str == null || str.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(str);
      return list
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSpotRateHistory(List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_spotHistKey, jsonEncode(items));
  }

  Future<List<Map<String, dynamic>>> loadSelfBalanceTransfers() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_selfTransferKey);
    if (str == null || str.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(str);
      return list
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSelfBalanceTransfers(List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selfTransferKey, jsonEncode(items));
  }

  Future<List<String>> loadRawMaterialParties() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_rawMaterialPartiesKey);
    if (str == null || str.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(str);
      return list.map((e) => e.toString()).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRawMaterialParties(List<String> names) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_rawMaterialPartiesKey, jsonEncode(names));
  }
}
