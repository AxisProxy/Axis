class ServerNameParser {
  ServerNameParser._();

  static String decodeDisplayName(String value) {
    final trimmed = value.trim();
    if (!trimmed.contains('%')) return trimmed;
    try {
      return Uri.decodeComponent(trimmed);
    } catch (_) {
      return trimmed;
    }
  }

  static String stripCountryPrefix(String raw) {
    final name = decodeDisplayName(raw);
    final runes = name.runes.toList();
    if (runes.length >= 2 &&
        runes[0] >= 0x1F1E6 &&
        runes[0] <= 0x1F1FF &&
        runes[1] >= 0x1F1E6 &&
        runes[1] <= 0x1F1FF) {
      final rest = String.fromCharCodes(runes.sublist(2)).trim();
      if (rest.isNotEmpty) return rest;
    }
    final match = RegExp(
      r'^[\[\(]?([A-Za-z]{2})[\]\)]?[\s\-_|:]+(.+)$',
    ).firstMatch(name);
    if (match != null) {
      final rest = (match.group(2) ?? '').trim();
      if (rest.isNotEmpty) return rest;
    }
    return name;
  }

  static String? extractCountryCode(String raw) {
    final decoded = decodeDisplayName(raw);
    final runes = decoded.runes.toList();
    for (var i = 0; i + 1 < runes.length; i++) {
      final a = runes[i];
      final b = runes[i + 1];
      if (a >= 0x1F1E6 && a <= 0x1F1FF && b >= 0x1F1E6 && b <= 0x1F1FF) {
        final c1 = String.fromCharCode('A'.codeUnitAt(0) + (a - 0x1F1E6));
        final c2 = String.fromCharCode('A'.codeUnitAt(0) + (b - 0x1F1E6));
        return '$c1$c2';
      }
    }
    final match = RegExp(
      r'^[\[\(]?([A-Za-z]{2})[\]\)]?[\s\-_|:]+',
    ).firstMatch(decoded);
    return match?.group(1)?.toUpperCase();
  }
}
