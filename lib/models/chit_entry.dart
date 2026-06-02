import 'dart:convert';

class ChitEntry {
  final String id;
  final String customerName;
  final String customerPhone;
  final double totalAmount;
  double paidAmount;
  final double? monthlyAmount;
  final List<Map<String, dynamic>> repayments;
  final DateTime createdAt;

  ChitEntry({
    required this.id,
    required this.customerName,
    required this.customerPhone,
    required this.totalAmount,
    required this.paidAmount,
    this.monthlyAmount,
    required this.repayments,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'totalAmount': totalAmount,
        'paidAmount': paidAmount,
        'monthlyAmount': monthlyAmount,
        'repayments': repayments,
        'createdAt': createdAt.toIso8601String(),
      };

  static double _d(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    final s = v.toString().trim().replaceAll(',', '');
    return double.tryParse(s) ?? 0;
  }

  static DateTime _parseDt(dynamic v) {
    if (v == null) return DateTime.now();
    if (v is DateTime) return v;
    final s = v.toString().trim();
    if (s.isEmpty) return DateTime.now();
    return DateTime.tryParse(s) ?? DateTime.now();
  }

  /// Row from GET /api/chit (snake_case or camelCase).
  factory ChitEntry.fromApiRow(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    var name = (json['customer_name'] ??
            json['customerName'] ??
            json['name'] ??
            '')
        .toString()
        .trim();
    if (name.isEmpty) name = 'Customer';
    final phone = (json['phone_number'] ??
            json['customerPhone'] ??
            json['phone'] ??
            '')
        .toString();
    final total = _d(json['total_amount'] ??
        json['totalAmount'] ??
        json['target_amount'] ??
        json['targetAmount'] ??
        json['chit_amount'] ??
        json['chitAmount'] ??
        json['amount'] ??
        json['total_chit_amount'] ??
        json['totalChitAmount']);
    var paid = _d(json['paid_amount'] ??
        json['paidAmount'] ??
        json['collected_amount'] ??
        json['collectedAmount'] ??
        json['total_paid'] ??
        json['totalPaid'] ??
        json['amount_paid'] ??
        json['amountPaid'] ??
        json['paid_total'] ??
        json['paidTotal']);
    final monthlyRaw = json['monthly_amount'] ?? json['monthlyAmount'];
    final monthly =
        monthlyRaw != null ? _d(monthlyRaw) : null;
    final created = _parseDt(json['created_at'] ?? json['createdAt']);

    final repayments = <Map<String, dynamic>>[];
    final hist = json['payment_history'] ??
        json['payments'] ??
        json['repayments'] ??
        json['chit_payments'] ??
        json['paymentHistory'] ??
        json['payment_records'] ??
        json['chitPayments'] ??
        json['collections'] ??
        json['ledger'];
    if (hist is List) {
      for (final e in hist) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        var cash = _d(m['cash'] ??
            m['cash_amount'] ??
            m['cashAmount'] ??
            m['cash_payment'] ??
            m['cashPayment']);
        var online = _d(m['online'] ??
            m['online_amount'] ??
            m['onlineAmount'] ??
            m['online_payment'] ??
            m['onlinePayment']);
        var amt = _d(m['amount'] ??
            m['payment_amount'] ??
            m['paymentAmount'] ??
            m['paid_amount'] ??
            m['paidAmount'] ??
            m['value'] ??
            m['total']);
        if (amt <= 0 && (cash > 0 || online > 0)) amt = cash + online;
        final type =
            (m['payment_type'] ?? m['paymentType'] ?? '').toString().toLowerCase();
        if (cash <= 0 && online <= 0 && amt > 0) {
          if (type == 'cash') cash = amt;
          if (type == 'online') online = amt;
        }
        final at = m['paid_at'] ??
            m['paidAt'] ??
            m['created_at'] ??
            m['createdAt'] ??
            m['payment_date'] ??
            m['paymentDate'] ??
            m['date'];
        repayments.add({
          'amount': amt,
          'cash': cash,
          'online': online,
          'paymentType': type,
          'paidAt': at?.toString() ?? DateTime.now().toIso8601String(),
        });
      }
    }

    if (paid <= 1e-9 && repayments.isNotEmpty) {
      paid = repayments.fold<double>(0, (s, r) => s + _d(r['amount']));
    }

    return ChitEntry(
      id: id,
      customerName: name,
      customerPhone: phone,
      totalAmount: total,
      paidAmount: paid,
      monthlyAmount: (monthly != null && monthly > 0) ? monthly : null,
      repayments: repayments,
      createdAt: created,
    );
  }

  /// List GET often omits [paidAmount] and payment rows. Re-applying that list
  /// would zero every card except ones refreshed via detail GET — merge cached
  /// payment data when the API row looks incomplete.
  static ChitEntry mergeListFetchWithCache(ChitEntry fromApi, ChitEntry? cached) {
    if (cached == null) return fromApi;
    if (fromApi.repayments.isNotEmpty) return fromApi;
    if (fromApi.paidAmount > 1e-6) return fromApi;
    if (cached.paidAmount <= 1e-6 && cached.repayments.isEmpty) return fromApi;
    return ChitEntry(
      id: fromApi.id,
      customerName: fromApi.customerName.trim().isNotEmpty
          ? fromApi.customerName
          : cached.customerName,
      customerPhone: fromApi.customerPhone.trim().isNotEmpty
          ? fromApi.customerPhone
          : cached.customerPhone,
      totalAmount:
          fromApi.totalAmount > 1e-6 ? fromApi.totalAmount : cached.totalAmount,
      paidAmount: cached.paidAmount,
      monthlyAmount: fromApi.monthlyAmount ?? cached.monthlyAmount,
      repayments:
          cached.repayments.map((e) => Map<String, dynamic>.from(e)).toList(),
      createdAt: fromApi.createdAt,
    );
  }

  factory ChitEntry.fromJson(Map<String, dynamic> json) => ChitEntry(
        id: json['id'],
        customerName: json['customerName'] ?? 'Unknown',
        customerPhone: json['customerPhone'] ?? '',
        totalAmount: ((json['totalAmount'] ?? json['amount'] ?? 0) as num).toDouble(),
        paidAmount: ((json['paidAmount'] ?? 0) as num).toDouble(),
        monthlyAmount: json['monthlyAmount'] != null ? (json['monthlyAmount'] as num).toDouble() : null,
        repayments: (json['repayments'] as List<dynamic>?)
                ?.map((e) => Map<String, dynamic>.from(e as Map))
                .toList() ??
            [],
        createdAt: DateTime.parse(json['createdAt']),
      );

  static List<ChitEntry> decodeList(String jsonStr) {
    if (jsonStr.isEmpty) return [];
    final List<dynamic> list = jsonDecode(jsonStr);
    return list.map((e) => ChitEntry.fromJson(e)).toList();
  }

  static String encodeList(List<ChitEntry> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());
}
