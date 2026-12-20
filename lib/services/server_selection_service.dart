class ServerSelectionService {
  ServerSelectionService._();

  static const Set<String> builtInTargets = {
    'DIRECT',
    'REJECT',
    'COMPATIBLE',
    'PASS',
  };

  static bool isSelectableNode(String name) =>
      !builtInTargets.contains(name.trim().toUpperCase());

  static String? pickFastestServer(
    Iterable<String> candidates,
    Map<String, int?> pingByServer,
  ) {
    String? bestName;
    int? bestMs;
    for (final name in candidates) {
      if (!isSelectableNode(name)) continue;
      final ms = pingByServer[name];
      if (ms == null || ms <= 0) continue;
      if (bestMs == null || ms < bestMs) {
        bestMs = ms;
        bestName = name;
      }
    }
    return bestName;
  }

  static String extractProtocolBadge(String link) {
    final trimmed = link.trim();
    final idx = trimmed.indexOf('://');
    if (idx <= 0) return '';
    final scheme = trimmed.substring(0, idx).toLowerCase();
    return switch (scheme) {
      'vless' => 'VLESS',
      'vmess' => 'VMess',
      'trojan' => 'Trojan',
      'ss' || 'shadowsocks' => 'SS',
      'hysteria2' || 'hy2' => 'Hy2',
      'hysteria' => 'Hy',
      'tuic' => 'TUIC',
      'wireguard' || 'wg' => 'WG',
      'socks' || 'socks5' || 'socks5h' => 'SOCKS',
      'http' || 'https' => 'HTTP',
      _ => '',
    };
  }
}
