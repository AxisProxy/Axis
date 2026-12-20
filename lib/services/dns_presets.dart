class DnsPreset {
  final String id;
  final String label;
  final String primary;
  final String secondary;

  const DnsPreset({
    required this.id,
    required this.label,
    required this.primary,
    required this.secondary,
  });

  bool matches(String currentPrimary, String currentSecondary) =>
      currentPrimary.trim().toLowerCase() == primary.toLowerCase() &&
      currentSecondary.trim().toLowerCase() == secondary.toLowerCase();
}

class DnsPresets {
  DnsPresets._();

  static const List<DnsPreset> all = [
    DnsPreset(
      id: 'cloudflare',
      label: 'Cloudflare',
      primary: 'https://1.1.1.1/dns-query',
      secondary: 'https://1.0.0.1/dns-query',
    ),
    DnsPreset(
      id: 'google',
      label: 'Google',
      primary: 'https://8.8.8.8/dns-query',
      secondary: 'https://8.8.4.4/dns-query',
    ),
    DnsPreset(
      id: 'adguard',
      label: 'AdGuard',
      primary: 'https://dns.adguard-dns.com/dns-query',
      secondary: 'https://1.1.1.1/dns-query',
    ),
    DnsPreset(
      id: 'quad9',
      label: 'Quad9',
      primary: 'https://dns.quad9.net/dns-query',
      secondary: 'https://9.9.9.9/dns-query',
    ),
  ];

  static DnsPreset? findMatch(String primary, String secondary) {
    for (final preset in all) {
      if (preset.matches(primary, secondary)) return preset;
    }
    return null;
  }
}
