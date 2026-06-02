/// Row from GET/POST/PUT `/api/suppliers`.
class Supplier {
  final int id;
  final String supplierName;
  final String phoneNumber;

  const Supplier({
    required this.id,
    required this.supplierName,
    required this.phoneNumber,
  });

  /// Shown in expense description / dropdown subtitle.
  String get displayLine {
    if (phoneNumber.isEmpty) return supplierName;
    return '$supplierName · $phoneNumber';
  }

  /// Stored in [expense.raw_material_party] / API payload.
  String get expensePartyValue => supplierName;

  factory Supplier.fromJson(Map<String, dynamic> json) {
    final idRaw = json['id'];
    final id = idRaw is int ? idRaw : int.tryParse('$idRaw') ?? 0;
    final name = (json['supplier_name'] ?? json['supplierName'] ?? '')
        .toString()
        .trim();
    final phone = (json['phone_number'] ?? json['phoneNumber'] ?? '')
        .toString()
        .trim();
    return Supplier(id: id, supplierName: name, phoneNumber: phone);
  }
}
