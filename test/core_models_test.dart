import 'package:flutter_test/flutter_test.dart';
import 'package:axis/app_paths.dart';
import 'package:axis/core_service.dart';

void main() {
  group('AppPaths.isPortableArg', () {
    test('recognizes -portable and --portable', () {
      expect(AppPaths.isPortableArg('-portable'), isTrue);
      expect(AppPaths.isPortableArg('--portable'), isTrue);
    });

    test('rejects unrelated arguments', () {
      expect(AppPaths.isPortableArg('/portable'), isFalse);
      expect(AppPaths.isPortableArg('-PORTABLE'), isFalse);
      expect(AppPaths.isPortableArg('-minimized'), isFalse);
      expect(AppPaths.isPortableArg(''), isFalse);
    });
  });

  group('CoreSettings defaults', () {
    test('exposes expected default values', () {
      const settings = CoreSettings();
      expect(settings.tunEnabled, isFalse);
      expect(settings.customDnsEnabled, isFalse);
      expect(settings.dnsPrimary, '1.1.1.1');
      expect(settings.dnsSecondary, '8.8.8.8');
      expect(settings.routingRules, isEmpty);
      expect(settings.routingMode, 'rule');
      expect(settings.allowLan, isFalse);
      expect(settings.ipv6, isFalse);
      expect(settings.mixedPort, 2080);
      expect(settings.splitTunnelMode, 'off');
      expect(settings.splitTunnelItems, isEmpty);
    });

    test('copyWith updates targeted fields cleanly', () {
      const base = CoreSettings();
      final next = base.copyWith(
        routingMode: 'global',
        allowLan: true,
        ipv6: true,
        mixedPort: 7890,
      );
      expect(next.routingMode, 'global');
      expect(next.allowLan, isTrue);
      expect(next.ipv6, isTrue);
      expect(next.mixedPort, 7890);
      expect(next.dnsPrimary, base.dnsPrimary);
    });
  });

  group('SubscriptionGroup helpers', () {
    test('computes usedBytes safely with nullable counters', () {
      const empty = SubscriptionGroup(
        id: '1',
        name: 'Empty',
        url: 'https://example.com',
        servers: [],
      );
      expect(empty.usedBytes, 0);

      const partial = SubscriptionGroup(
        id: '2',
        name: 'Partial',
        url: 'https://example.com',
        servers: [],
        uploadBytes: 1024,
      );
      expect(partial.usedBytes, 1024);

      const full = SubscriptionGroup(
        id: '3',
        name: 'Full',
        url: 'https://example.com',
        servers: [],
        uploadBytes: 512,
        downloadBytes: 2048,
      );
      expect(full.usedBytes, 2560);
    });

    test('reports hasActiveScript accurately', () {
      const noScript = SubscriptionGroup(
        id: '1',
        name: 'None',
        url: 'https://example.com',
        servers: [],
      );
      expect(noScript.hasActiveScript, isFalse);

      const whitespaceScript = SubscriptionGroup(
        id: '2',
        name: 'Blank',
        url: 'https://example.com',
        servers: [],
        extensionScript: '   \n\t  ',
        extensionScriptEnabled: true,
      );
      expect(whitespaceScript.hasActiveScript, isFalse);

      const disabledScript = SubscriptionGroup(
        id: '3',
        name: 'Disabled',
        url: 'https://example.com',
        servers: [],
        extensionScript: 'function main(c) { return c; }',
        extensionScriptEnabled: false,
      );
      expect(disabledScript.hasActiveScript, isFalse);

      const activeScript = SubscriptionGroup(
        id: '4',
        name: 'Active',
        url: 'https://example.com',
        servers: [],
        extensionScript: 'function main(c) { return c; }',
        extensionScriptEnabled: true,
      );
      expect(activeScript.hasActiveScript, isTrue);
    });
  });
}
