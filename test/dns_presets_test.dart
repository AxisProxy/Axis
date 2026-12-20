import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/dns_presets.dart';

void main() {
  group('DnsPresets', () {
    test('contains unique preset IDs and valid HTTPS DoH endpoints', () {
      final ids = DnsPresets.all.map((p) => p.id).toSet();
      expect(ids.length, DnsPresets.all.length);
      expect(ids, containsAll(['cloudflare', 'google', 'adguard', 'quad9']));
      for (final preset in DnsPresets.all) {
        expect(preset.primary, startsWith('https://'));
        expect(preset.secondary, startsWith('https://'));
      }
    });

    test('matches case-insensitively with whitespace trimmed', () {
      final match = DnsPresets.findMatch(
        '  HTTPS://1.1.1.1/dns-query ',
        'https://1.0.0.1/dns-query',
      );
      expect(match?.id, 'cloudflare');
    });

    test('returns null for custom DNS servers', () {
      expect(DnsPresets.findMatch('1.1.1.1', '8.8.8.8'), isNull);
    });
  });
}
