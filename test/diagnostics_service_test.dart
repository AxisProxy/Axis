import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/diagnostics_service.dart';

void main() {
  group('DiagnosticsService.probeTarget', () {
    late HttpServer server;
    late int port;

    setUpAll(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      port = server.port;
      server.listen((req) async {
        if (req.uri.path == '/ok') {
          req.response.statusCode = 204;
        } else {
          req.response.statusCode = 500;
        }
        await req.response.close();
      });
    });

    tearDownAll(() async {
      await server.close(force: true);
    });

    test('reports reachable on 204 response with latency', () async {
      final result = await DiagnosticsService.probeTarget(
        ConnectivityTarget(
          id: 'ok',
          label: 'OK',
          url: 'http://127.0.0.1:$port/ok',
        ),
        useLocalProxy: false,
        proxyPort: 2080,
      );
      expect(result.ok, isTrue);
      expect(result.statusCode, 204);
      expect(result.latencyMs, isNotNull);
      expect(result.error, isNull);
    });

    test('reports failure on 500 response', () async {
      final result = await DiagnosticsService.probeTarget(
        ConnectivityTarget(
          id: 'fail',
          label: 'FAIL',
          url: 'http://127.0.0.1:$port/fail',
        ),
        useLocalProxy: false,
        proxyPort: 2080,
      );
      expect(result.ok, isFalse);
      expect(result.statusCode, 500);
    });

    test('reports failure on unreachable port', () async {
      final result = await DiagnosticsService.probeTarget(
        const ConnectivityTarget(
          id: 'dead',
          label: 'Dead',
          url: 'http://127.0.0.1:1/unreachable',
        ),
        useLocalProxy: false,
        proxyPort: 2080,
        timeout: const Duration(milliseconds: 500),
      );
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });
  });

  group('DiagnosticsService.filterConfigLines', () {
    const sample = '''
mixed-port: 2080
allow-lan: false
dns:
  enable: true
  nameserver:
    - https://1.1.1.1/dns-query
''';

    test('returns all lines when query is blank', () {
      final lines = DiagnosticsService.filterConfigLines(sample, '   ');
      expect(lines.length, greaterThanOrEqualTo(6));
    });

    test('filters case-insensitively', () {
      final lines = DiagnosticsService.filterConfigLines(sample, 'DNS');
      expect(lines.length, 2);
      expect(lines.first, 'dns:');
    });
  });

  group('DiagnosticsService.buildReport', () {
    test('builds readable markdown report with probe results', () {
      final report = DiagnosticsService.buildReport(
        platform: 'windows',
        isConnected: true,
        proxyMode: 'TUN',
        routingMode: 'rule',
        mixedPort: 2080,
        allowLan: false,
        ipv6: true,
        customDnsEnabled: true,
        splitTunnelMode: 'bypass',
        splitTunnelCount: 3,
        probeResults: const [
          ConnectivityProbeResult(
            target: ConnectivityTarget(
              id: 'cf',
              label: 'Cloudflare',
              url: 'https://cp.cloudflare.com/generate_204',
            ),
            ok: true,
            statusCode: 204,
            latencyMs: 42,
          ),
        ],
      );
      expect(report, contains('### Axis Diagnostic Report'));
      expect(report, contains('Platform: windows'));
      expect(report, contains('Mixed port: 2080'));
      expect(report, contains('IPv6: on'));
      expect(report, contains('Split tunneling: bypass (3 items)'));
      expect(report, contains('Cloudflare: OK (204, 42 ms)'));
    });
  });
}
