import 'package:intl/intl.dart';

/// Full rupee display with grouping (e.g. 85,000 — no K/L abbreviations).
String formatRupeeFull(double v) {
  if (v.isNaN || v.isInfinite) return '0';
  final abs = v.abs();
  final hasMeaningfulDecimals = (abs * 100).round() % 100 != 0;
  if (hasMeaningfulDecimals) {
    return NumberFormat('#,##,###.##').format(v);
  }
  return NumberFormat('#,##,###').format(v.round());
}
