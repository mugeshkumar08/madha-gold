import 'dart:convert';
import 'transaction_model.dart';

enum OrderStatus { pending, settled }

class CustomerOrder {
  final String id;
  final String? customerId;
  final String customerName;
  final String customerPhone;
  final String productType;
  final String metalType; // gold | silver
  final String? customProductName;
  final String? billNo;
  final String? note;
  final DateTime date; // order/bill date (can be edited while creating)
  final double? weightGrams;
  final double totalAmount;
  double paidAmount;
  final List<SaleLineItem>? orderLines; // per-product grams & amount (optional)
  final double advanceCashAmount;
  final double advanceOnlineAmount;
  final double? oldGoldWeight;
  final double? oldGoldAmount;
  final double? oldSilverWeight;
  final double? oldSilverAmount;
  OrderStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  CustomerOrder({
    required this.id,
    this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.productType,
    this.metalType = 'gold',
    this.customProductName,
    this.billNo,
    this.note,
    required this.date,
    this.weightGrams,
    required this.totalAmount,
    required this.paidAmount,
    this.orderLines,
    this.advanceCashAmount = 0,
    this.advanceOnlineAmount = 0,
    this.oldGoldWeight,
    this.oldGoldAmount,
    this.oldSilverWeight,
    this.oldSilverAmount,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Remaining cash to collect: item total minus advances and old gold/silver trade-in.
  /// Prefer this over [totalAmount] - [paidAmount] because API [paidAmount] / pending
  /// may not include old-metal credit.
  double get pendingDue {
    final raw = totalAmount -
        advanceCashAmount -
        advanceOnlineAmount -
        (oldGoldAmount ?? 0) -
        (oldSilverAmount ?? 0);
    return raw < 0 ? 0.0 : raw;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'productType': productType,
        'metalType': metalType,
        'customProductName': customProductName,
        'billNo': billNo,
        'note': note,
        'date': date.toIso8601String(),
        'weightGrams': weightGrams,
        'totalAmount': totalAmount,
        'paidAmount': paidAmount,
        if (orderLines != null) 'orderLines': orderLines!.map((e) => e.toJson()).toList(),
        'advanceCashAmount': advanceCashAmount,
        'advanceOnlineAmount': advanceOnlineAmount,
        'oldGoldWeight': oldGoldWeight,
        'oldGoldAmount': oldGoldAmount,
        'oldSilverWeight': oldSilverWeight,
        'oldSilverAmount': oldSilverAmount,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  static double _toDouble(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    final s = v.toString().trim().replaceAll(',', '');
    return double.tryParse(s) ?? 0;
  }

  static DateTime _parseDate(dynamic v) {
    if (v == null) return DateTime.now();
    if (v is DateTime) return v;
    final s = v.toString().trim();
    if (s.isEmpty) return DateTime.now();
    return DateTime.tryParse(s) ??
        DateTime.tryParse('${s.split(' ').first}T00:00:00') ??
        DateTime.now();
  }

  static List<SaleLineItem> _parseOrderLines(Map<String, dynamic> json) {
    dynamic raw =
        json['products'] ??
            json['order_products'] ??
            json['orderProducts'] ??
            json['items'] ??
            json['order_items'] ??
            json['orderItems'];
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        raw = null;
      }
    }
    if (raw is! List) return const <SaleLineItem>[];
    final out = <SaleLineItem>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final amount = _toDouble(m['amount'] ??
          m['ammount'] ??
          m['product_amount'] ??
          m['productAmount'] ??
          m['line_amount'] ??
          m['lineAmount'] ??
          m['total_amount']);
      final weight = _toDouble(
          m['weight'] ??
              m['wieght'] ??
              m['product_weight'] ??
              m['productWeight'] ??
              m['weight_grams'] ??
              m['weightGrams'] ??
              m['gram'] ??
              m['grams'] ??
              m['qty_weight'] ??
              m['qtyWeight']);
      if (amount <= 0.0001 && weight <= 0.0001) continue;
      final label = (m['product_name'] ?? m['productName'] ?? m['name'] ?? '')
          .toString()
          .trim();
      final pType =
          (m['product_type'] ??
                  m['productType'] ??
                  m['prodcut_type'] ??
                  m['product'] ??
                  '')
              .toString()
              .trim();
      final key = pType.startsWith('api:')
          ? pType
          : 'custom:${label.isEmpty ? (pType.isEmpty ? 'Product' : pType) : label}';
      final metal = (m['metal_type'] ?? m['metalType'] ?? 'gold')
          .toString()
          .toLowerCase()
          .trim();
      out.add(SaleLineItem(
        productKey: key,
        label: label.isEmpty ? (pType.isEmpty ? 'Product' : pType) : label,
        metalType: metal == 'silver' ? 'silver' : 'gold',
        weightGrams: weight > 0.0001 ? weight : null,
        amount: amount > 0.0001 ? amount : 0,
      ));
    }
    return out;
  }

  /// Row from GET /api/orders (MySQL snake_case or camelCase JSON).
  factory CustomerOrder.fromApiRow(Map<String, dynamic> json) {
    Map<String, dynamic>? nestedCustomer;
    final c = json['customer'];
    if (c is Map) {
      nestedCustomer = Map<String, dynamic>.from(c);
    }
    Map<String, dynamic>? amountMap;
    final amountNode = json['amount'];
    if (amountNode is Map) {
      amountMap = Map<String, dynamic>.from(amountNode);
    }
    Map<String, dynamic>? advanceMap;
    final advanceNode = amountMap?['advance'];
    if (advanceNode is Map) {
      advanceMap = Map<String, dynamic>.from(advanceNode);
    }
    Map<String, dynamic>? oldMetalsMap;
    final oldNode = json['oldMetals'] ?? json['old_metals'];
    if (oldNode is Map) {
      oldMetalsMap = Map<String, dynamic>.from(oldNode);
    }
    Map<String, dynamic>? oldGoldMap;
    final oldGoldNode = oldMetalsMap?['gold'];
    if (oldGoldNode is Map) {
      oldGoldMap = Map<String, dynamic>.from(oldGoldNode);
    }
    Map<String, dynamic>? oldSilverMap;
    final oldSilverNode = oldMetalsMap?['silver'];
    if (oldSilverNode is Map) {
      oldSilverMap = Map<String, dynamic>.from(oldSilverNode);
    }
    Map<String, dynamic>? datesMap;
    final datesNode = json['dates'];
    if (datesNode is Map) {
      datesMap = Map<String, dynamic>.from(datesNode);
    }
    final id = (json['id'] ??
            json['order_id'] ??
            json['orderId'] ??
            '')
        .toString();
    final total = _toDouble(
        json['total_amount'] ?? json['totalAmount'] ?? amountMap?['total']);
    final pending = _toDouble(
        json['pending_balance'] ?? json['pendingBalance'] ?? amountMap?['pending']);
    final advCash = _toDouble(json['advance_cash_amount'] ??
        json['advanceCashAmount'] ??
        advanceMap?['cash']);
    final advOnline = _toDouble(json['advance_online_amount'] ??
        json['advanceOnlineAmount'] ??
        advanceMap?['online']);
    final ogw = _toDouble(json['old_gold_weight'] ??
        json['oldGoldWeight'] ??
        oldGoldMap?['weight']);
    final oga = _toDouble(json['old_gold_amount'] ??
        json['oldGoldAmount'] ??
        oldGoldMap?['amount']);
    final osw = _toDouble(json['old_silver_weight'] ??
        json['oldSilverWeight'] ??
        oldSilverMap?['weight']);
    final osa = _toDouble(json['old_silver_amount'] ??
        json['oldSilverAmount'] ??
        oldSilverMap?['amount']);
    final paidFromComponents = advCash + advOnline + oga + osa;
    final paidFromPending = (total - pending).clamp(0.0, total * 2 + 1);
    // Some APIs omit old-gold/silver from pending_balance; prefer explicit fields when they show more credit.
    final paidAmount = paidFromComponents > paidFromPending + 0.01
        ? paidFromComponents
        : paidFromPending;
    final orderLines = _parseOrderLines(json);
    String orderMetal = (json['metal_type'] ?? json['metalType'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (orderMetal.isEmpty && orderLines.isNotEmpty) {
      final metals = orderLines.map((l) => l.metalType.toLowerCase()).toSet();
      if (metals.length == 1) {
        final m = metals.first;
        orderMetal = (m == 'silver') ? 'silver' : 'gold';
      } else if (metals.length > 1) {
        orderMetal = 'mixed';
      }
    }
    if (orderMetal.isEmpty) orderMetal = 'gold';
    double? weight;
    final directWeight = _toDouble(
      json['weight_grams'] ??
          json['weightGrams'] ??
          json['weight'] ??
          json['product_weight'] ??
          json['productWeight'] ??
          json['total_weight'] ??
          json['totalWeight'] ??
          json['total_grams'] ??
          json['totalGrams'] ??
          json['gram'] ??
          json['grams'],
    );
    if (directWeight > 0.0001) {
      weight = directWeight;
    } else if (orderLines.isNotEmpty) {
      var sum = 0.0;
      var any = false;
      for (final l in orderLines) {
        if (l.weightGrams != null && l.weightGrams! > 0.0001) {
          any = true;
          sum += l.weightGrams!;
        }
      }
      if (any) weight = sum;
    }
    final notes =
        (json['notes'] ?? json['note'] ?? json['description'] ?? '').toString();
    String? productsTitle;
    String? noteOut;
    if (notes.isNotEmpty) {
      final lines = notes.split('\n');
      if (lines.isNotEmpty && lines.first.startsWith('Products:')) {
        productsTitle =
            lines.first.substring('Products:'.length).trim();
        noteOut = lines.skip(1).join('\n').trim();
        if (noteOut.isEmpty) noteOut = null;
      } else {
        noteOut = notes;
      }
    }
    final displayTitle = productsTitle ??
        (noteOut != null && noteOut.isNotEmpty
            ? (noteOut.length > 80 ? '${noteOut.substring(0, 77)}...' : noteOut)
            : 'Order');
    final statusRaw =
        (json['status'] ?? 'pending').toString().toLowerCase();
    final status = (statusRaw == 'completed' || statusRaw == 'settled')
        ? OrderStatus.settled
        : OrderStatus.pending;
    final created = _parseDate(
        json['created_at'] ?? json['createdAt'] ?? datesMap?['createdAt']);
    final updated = _parseDate(
        json['updated_at'] ?? json['updatedAt'] ?? datesMap?['updatedAt'] ?? created);
    final orderDate = _parseDate(
        json['order_date'] ?? json['orderDate'] ?? datesMap?['order'] ?? created);
    final bill = (json['bill_no'] ?? json['billNo'])?.toString();
    final phone = (json['phone_number'] ??
            json['phoneNumber'] ??
            json['PhoneNumber'] ??
            nestedCustomer?['phone_number'] ??
            nestedCustomer?['phoneNumber'] ??
            nestedCustomer?['phone'] ??
            nestedCustomer?['mobile'] ??
            json['phone'] ??
            '')
        .toString();
    final customerIdRaw =
        (json['customer_id'] ??
                json['customerId'] ??
                json['cust_id'] ??
                nestedCustomer?['customer_id'] ??
                nestedCustomer?['customerId'] ??
                nestedCustomer?['id'] ??
                nestedCustomer?['cust_id'] ??
                '')
            .toString()
            .trim();
    final customerId = customerIdRaw.isEmpty ? null : customerIdRaw;
    var name = (json['customer_name'] ??
            json['customerName'] ??
            json['CustomerName'] ??
            json['name'] ??
            json['cust_name'] ??
            json['clientName'] ??
            nestedCustomer?['customer_name'] ??
            nestedCustomer?['customerName'] ??
            nestedCustomer?['name'] ??
            '')
        .toString()
        .trim();
    if (name.isEmpty) name = 'Customer';
    final productType =
        (orderLines.length == 1 && orderLines.first.productKey.startsWith('api:'))
            ? orderLines.first.productKey
            : 'other';

    return CustomerOrder(
      id: id,
      customerId: customerId,
      customerName: name,
      customerPhone: phone,
      productType: productType,
      metalType: orderMetal,
      customProductName: displayTitle,
      billNo: bill != null && bill.isNotEmpty ? bill : null,
      note: noteOut,
      date: orderDate,
      weightGrams: weight,
      totalAmount: total,
      paidAmount: paidAmount,
      orderLines: orderLines.isEmpty ? null : orderLines,
      advanceCashAmount: advCash,
      advanceOnlineAmount: advOnline,
      oldGoldWeight: ogw > 0.0001 ? ogw : null,
      oldGoldAmount: oga > 0.0001 ? oga : null,
      oldSilverWeight: osw > 0.0001 ? osw : null,
      oldSilverAmount: osa > 0.0001 ? osa : null,
      status: status,
      createdAt: created,
      updatedAt: updated,
    );
  }

  factory CustomerOrder.fromJson(Map<String, dynamic> json) => CustomerOrder(
        id: json['id'],
        customerId: json['customerId']?.toString(),
        customerName: json['customerName'] ?? 'Unknown',
        customerPhone: json['customerPhone'] ?? '',
        productType: json['productType'] ?? 'other',
        metalType: json['metalType'] ?? 'gold',
        customProductName: json['customProductName'],
        billNo: json['billNo'],
        note: json['note'],
        date: json['date'] != null ? DateTime.parse(json['date']) : DateTime.parse(json['createdAt']),
        weightGrams: json['weightGrams'] != null ? (json['weightGrams'] as num).toDouble() : null,
        totalAmount: (json['totalAmount'] as num).toDouble(),
        paidAmount: (json['paidAmount'] as num).toDouble(),
        orderLines: (json['orderLines'] as List<dynamic>?)
            ?.map((e) => SaleLineItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        advanceCashAmount: json['advanceCashAmount'] != null
            ? (json['advanceCashAmount'] as num).toDouble()
            : 0,
        advanceOnlineAmount: json['advanceOnlineAmount'] != null
            ? (json['advanceOnlineAmount'] as num).toDouble()
            : 0,
        oldGoldWeight: json['oldGoldWeight'] != null ? (json['oldGoldWeight'] as num).toDouble() : null,
        oldGoldAmount: json['oldGoldAmount'] != null ? (json['oldGoldAmount'] as num).toDouble() : null,
        oldSilverWeight: json['oldSilverWeight'] != null ? (json['oldSilverWeight'] as num).toDouble() : null,
        oldSilverAmount: json['oldSilverAmount'] != null ? (json['oldSilverAmount'] as num).toDouble() : null,
        status: OrderStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => OrderStatus.pending,
        ),
        createdAt: DateTime.parse(json['createdAt']),
        updatedAt: json['updatedAt'] != null ? DateTime.parse(json['updatedAt']) : DateTime.parse(json['createdAt']),
      );

  static List<CustomerOrder> decodeList(String jsonStr) {
    if (jsonStr.isEmpty) return [];
    final List<dynamic> list = jsonDecode(jsonStr);
    return list.map((e) => CustomerOrder.fromJson(e)).toList();
  }

  static String encodeList(List<CustomerOrder> orders) =>
      jsonEncode(orders.map((o) => o.toJson()).toList());
}
