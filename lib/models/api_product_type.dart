// Product type row from GET /api/product-types (MySQL: id, product_type, created_at).
// POST/PUT body: { "product_type": "Ring" } or ASCII-safe "emoji_<hex> Ring" (see below).
// The server often rejects raw Unicode in `product_type`; we encode emoji as hex so the
// stored string uses only letters, digits, spaces, hyphens, and underscores.

class ApiProductType {
  final String id;
  final String name;
  final String emoji;

  const ApiProductType({
    required this.id,
    required this.name,
    required this.emoji,
  });

  /// Single field sent to the API (create/update). Emoji is encoded as `emoji_<hex> name`
  /// so strict server validation (ASCII-only) still accepts the value.
  static String encodeProductTypeField(String name, String emoji) {
    final n = name.trim();
    if (n.isEmpty) return '';
    final em = emoji.trim();
    if (em.isEmpty || em == '📦') return n;
    final token = _emojiToAsciiToken(em);
    if (token.isEmpty) return n;
    return '$token $n'.trim();
  }

  static String _emojiToAsciiToken(String emoji) {
    final runes = emoji.runes.toList();
    if (runes.isEmpty) return '';
    final hex = runes.map((r) => r.toRadixString(16)).join('_');
    return 'emoji_$hex';
  }

  static String? _hexUnderscoreToEmoji(String hexPart) {
    try {
      final parts = hexPart.split('_');
      final codes = <int>[];
      for (final p in parts) {
        if (p.isEmpty) continue;
        codes.add(int.parse(p, radix: 16));
      }
      if (codes.isEmpty) return null;
      return String.fromCharCodes(codes);
    } catch (_) {
      return null;
    }
  }

  static (String emoji, String label)? _tryDecodeAsciiEmojiPrefix(String raw) {
    final m = RegExp(r'^emoji_([0-9a-fA-F_]+)\s+(.+)$').firstMatch(raw.trim());
    if (m == null) return null;
    final hexPart = m.group(1)!;
    final label = m.group(2)!.trim();
    if (label.isEmpty) return null;
    final em = _hexUnderscoreToEmoji(hexPart);
    if (em == null || em.isEmpty) return null;
    return (em, label);
  }

  static bool _looksLikeAsciiWord(String s) =>
      RegExp(r'^[a-zA-Z][a-zA-Z\-]*$').hasMatch(s);

  /// Splits stored `product_type` into chip emoji + label.
  static (String emoji, String label) splitProductTypeDisplay(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return ('📦', 'Product');
    final ascii = _tryDecodeAsciiEmojiPrefix(t);
    if (ascii != null) return ascii;
    final idx = t.indexOf(' ');
    if (idx > 0 && idx < t.length - 1) {
      final head = t.substring(0, idx);
      final tail = t.substring(idx + 1).trim();
      if (tail.isNotEmpty && !_looksLikeAsciiWord(head)) {
        return (head, tail);
      }
    }
    return ('📦', t);
  }

  factory ApiProductType.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['_id'];
    final id = rawId == null ? '' : rawId.toString().trim();
    final raw = (json['product_type'] ??
            json['productType'] ??
            json['name'] ??
            json['product_name'] ??
            json['type_name'] ??
            json['label'] ??
            '')
        .toString()
        .trim();
    if (raw.isEmpty) {
      return ApiProductType(id: id, name: 'Product', emoji: '📦');
    }
    final (emoji, name) = splitProductTypeDisplay(raw);
    return ApiProductType(id: id, name: name, emoji: emoji);
  }
}
