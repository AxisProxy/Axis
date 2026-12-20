import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/server_selection_service.dart';

void main() {
  group('ServerSelectionService.pickFastestServer', () {
    test('returns candidate with lowest positive latency', () {
      final result = ServerSelectionService.pickFastestServer(
        ['DE-1', 'NL-1', 'US-1', 'JP-1'],
        {'DE-1': 120, 'NL-1': 45, 'US-1': 230, 'JP-1': 0},
      );
      expect(result, 'NL-1');
    });

    test('ignores built-in targets, null, zero, and negative latencies', () {
      final result = ServerSelectionService.pickFastestServer(
        ['DIRECT', 'REJECT', 'A', 'B', 'C'],
        {'DIRECT': 1, 'REJECT': 1, 'A': null, 'B': 0, 'C': -5},
      );
      expect(result, isNull);
    });
  });

  group('ServerSelectionService.extractProtocolBadge', () {
    test('maps known proxy schemes to compact badges', () {
      expect(ServerSelectionService.extractProtocolBadge('vless://abc'), 'VLESS');
      expect(ServerSelectionService.extractProtocolBadge('VMESS://abc'), 'VMess');
      expect(ServerSelectionService.extractProtocolBadge('trojan://abc'), 'Trojan');
      expect(ServerSelectionService.extractProtocolBadge('ss://abc'), 'SS');
      expect(ServerSelectionService.extractProtocolBadge('hysteria2://abc'), 'Hy2');
      expect(ServerSelectionService.extractProtocolBadge('hy2://abc'), 'Hy2');
      expect(ServerSelectionService.extractProtocolBadge('tuic://abc'), 'TUIC');
      expect(ServerSelectionService.extractProtocolBadge('wg://abc'), 'WG');
      expect(ServerSelectionService.extractProtocolBadge('socks5://abc'), 'SOCKS');
      expect(ServerSelectionService.extractProtocolBadge('http://abc'), 'HTTP');
    });

    test('returns empty string for unknown or malformed links', () {
      expect(ServerSelectionService.extractProtocolBadge('not-a-link'), isEmpty);
      expect(ServerSelectionService.extractProtocolBadge('ftp://example.com'), isEmpty);
      expect(ServerSelectionService.extractProtocolBadge(''), isEmpty);
    });
  });
}
