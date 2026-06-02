// Parse dates from API payloads (ISO strings, Unix seconds/ms, MySQL-style fields).

DateTime? parseFlexibleApiDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  if (raw is int) {
    return _fromUnixInt(raw);
  }
  if (raw is num) {
    return _fromUnixInt(raw.toInt());
  }
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s);
}

DateTime? _fromUnixInt(int v) {
  // Seconds are ~1.7e9 in 2026; ms are ~1.7e12.
  if (v > 10000000000) {
    return DateTime.fromMillisecondsSinceEpoch(v, isUtc: true).toLocal();
  }
  return DateTime.fromMillisecondsSinceEpoch(v * 1000, isUtc: true).toLocal();
}

// Best-effort timestamp for store balance transfer rows from GET …/transfer/history.
DateTime? transferMapDate(Map<String, dynamic> m) {
  for (final k in [
    'createdAt',
    'created_at',
    'transfer_date',
    'transferDate',
    'updatedAt',
    'updated_at',
    'date',
  ]) {
    final d = parseFlexibleApiDate(m[k]);
    if (d != null) return d;
  }
  return null;
}
