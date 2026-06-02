import 'dart:convert';

class OldBalanceEntry {
  final String id;
  final String customerName;
  final String customerPhone;
  /// Server `total_amount` (current row value).
  final double totalAmount;
  /// Initial split recorded when creating the old-balance entry.
  final double initialCashAmount;
  final double initialOnlineAmount;
  /// Sum of recorded payments (from history when present).
  double paidAmount;
  final List<Map<String, dynamic>> repayments;
  final DateTime createdAt;

  OldBalanceEntry({
    required this.id,
    required this.customerName,
    required this.customerPhone,
    required this.totalAmount,
    this.initialCashAmount = 0,
    this.initialOnlineAmount = 0,
    required this.paidAmount,
    required this.repayments,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'totalAmount': totalAmount,
        'initialCashAmount': initialCashAmount,
        'initialOnlineAmount': initialOnlineAmount,
        'paidAmount': paidAmount,
        'repayments': repayments,
        'createdAt': createdAt.toIso8601String(),
      };

  static double _d(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static DateTime _parseDt(dynamic v) {
    if (v == null) return DateTime.now();
    if (v is DateTime) return v;
    final s = v.toString().trim();
    if (s.isEmpty) return DateTime.now();
    return DateTime.tryParse(s) ?? DateTime.now();
  }

  factory OldBalanceEntry.fromApiRow(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    var name = (json['customer_name'] ??
            json['customerName'] ??
            json['name'] ??
            '')
        .toString()
        .trim();
    if (name.isEmpty) name = 'Customer';
    final phone = (json['phone_number'] ??
            json['phoneNumber'] ??
            json['phone'] ??
            '')
        .toString();
    final total = _d(json['total_amount'] ?? json['totalAmount']);
    final initialCash = _d(
      json['cash_amount'] ??
          json['cashAmount'] ??
          json['initial_cash_amount'] ??
          json['initialCashAmount'],
    );
    final initialOnline = _d(
      json['online_amount'] ??
          json['onlineAmount'] ??
          json['initial_online_amount'] ??
          json['initialOnlineAmount'],
    );
    final created = _parseDt(json['created_at'] ?? json['createdAt']);

    final repayments = <Map<String, dynamic>>[];
    final hist = json['payment_history'] ??
        json['paymentHistory'] ??
        json['payments'] ??
        json['old_balance_payments'] ??
        json['oldBalancePayments'];
    if (hist is List) {
      for (final e in hist) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        final cash = _d(m['cash'] ?? m['cash_amount'] ?? m['cashAmount']);
        final online = _d(m['online'] ?? m['online_amount'] ?? m['onlineAmount']);
        var amt = _d(m['payment_amount'] ??
            m['paymentAmount'] ??
            m['amount'] ??
            m['paid_amount'] ??
            m['paidAmount']);
        if (amt <= 0 && (cash > 0 || online > 0)) amt = cash + online;
        final type = (m['payment_type'] ?? m['paymentType'] ?? '').toString();
        final at = m['created_at'] ??
            m['createdAt'] ??
            m['paid_at'] ??
            m['paidAt'];
        repayments.add({
          'amount': amt,
          'cash': type == 'cash' ? amt : cash,
          'online': type == 'online' ? amt : online,
          'paymentType': type,
          'paidAt': at?.toString() ?? DateTime.now().toIso8601String(),
        });
      }
    }

    var paid = repayments.fold<double>(0, (s, r) => s + _d(r['amount']));

    return OldBalanceEntry(
      id: id,
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      initialCashAmount: initialCash,
      initialOnlineAmount: initialOnline,
      paidAmount: paid,
      repayments: repayments,
      createdAt: created,
    );
  }

  static OldBalanceEntry mergeListFetchWithCache(
    OldBalanceEntry fromApi,
    OldBalanceEntry? cached,
  ) {
    if (cached == null) return fromApi;
    if (fromApi.repayments.isNotEmpty) return fromApi;
    if (fromApi.paidAmount > 1e-6) return fromApi;
    if (cached.paidAmount <= 1e-6 && cached.repayments.isEmpty) {
      return fromApi;
    }
    return OldBalanceEntry(
      id: fromApi.id,
      customerName: fromApi.customerName.trim().isNotEmpty
          ? fromApi.customerName
          : cached.customerName,
      customerPhone: fromApi.customerPhone.trim().isNotEmpty
          ? fromApi.customerPhone
          : cached.customerPhone,
      totalAmount: fromApi.totalAmount,
      initialCashAmount: fromApi.initialCashAmount > 0
          ? fromApi.initialCashAmount
          : cached.initialCashAmount,
      initialOnlineAmount: fromApi.initialOnlineAmount > 0
          ? fromApi.initialOnlineAmount
          : cached.initialOnlineAmount,
      paidAmount: cached.paidAmount,
      repayments:
          cached.repayments.map((e) => Map<String, dynamic>.from(e)).toList(),
      createdAt: fromApi.createdAt,
    );
  }

  factory OldBalanceEntry.fromJson(Map<String, dynamic> json) =>
      OldBalanceEntry(
        id: '${json['id']}',
        customerName: json['customerName'] ?? 'Unknown',
        customerPhone: json['customerPhone'] ?? '',
        totalAmount: ((json['totalAmount'] ?? 0) as num).toDouble(),
        initialCashAmount:
            ((json['initialCashAmount'] ?? 0) as num).toDouble(),
        initialOnlineAmount:
            ((json['initialOnlineAmount'] ?? 0) as num).toDouble(),
        paidAmount: ((json['paidAmount'] ?? 0) as num).toDouble(),
        repayments: (json['repayments'] as List<dynamic>?)
                ?.map((e) => Map<String, dynamic>.from(e as Map))
                .toList() ??
            [],
        createdAt: DateTime.parse(json['createdAt']),
      );

  static List<OldBalanceEntry> decodeList(String jsonStr) {
    if (jsonStr.isEmpty) return [];
    final List<dynamic> list = jsonDecode(jsonStr);
    return list.map((e) => OldBalanceEntry.fromJson(e)).toList();
  }

  static String encodeList(List<OldBalanceEntry> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());
}
