import 'dart:async';
import 'dart:io';
import '../app_paths.dart';

class ConnectivityTarget {
  final String id;
  final String label;
  final String url;

  const ConnectivityTarget({
    required this.id,
    required this.label,
    required this.url,
  });
}

class ConnectivityProbeResult {
  final ConnectivityTarget target;
  final bool ok;
  final int? statusCode;
  final int? latencyMs;
  final String? error;

  const ConnectivityProbeResult({
    required this.target,
    required this.ok,
    this.statusCode,
    this.latencyMs,
    this.error,
  });
}

class DiagnosticsService {
  DiagnosticsService._();

  static const List<ConnectivityTarget> defaultTargets = [
    ConnectivityTarget(
      id: 'cloudflare',
      label: 'Cloudflare',
      url: 'https://cp.cloudflare.com/generate_204',
    ),
    ConnectivityTarget(
      id: 'google',
      label: 'Google',
      url: 'https://www.gstatic.com/generate_204',
    ),
    ConnectivityTarget(
      id: 'github',
      label: 'GitHub',
      url: 'https://api.github.com',
    ),
    ConnectivityTarget(
      id: 'youtube',
      label: 'YouTube',
      url: 'https://www.youtube.com/generate_204',
    ),
    ConnectivityTarget(
      id: 'telegram',
      label: 'Telegram',
      url: 'https://telegram.org',
    ),
    ConnectivityTarget(
      id: 'openai',
      label: 'OpenAI',
      url: 'https://api.openai.com',
    ),
  ];

  static Future<ConnectivityProbeResult> probeTarget(
    ConnectivityTarget target, {
    required bool useLocalProxy,
    required int proxyPort,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final client = HttpClient();
    final sw = Stopwatch()..start();
    try {
      client.connectionTimeout = timeout;
      if (useLocalProxy) {
        client.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
      } else {
        client.findProxy = (_) => 'DIRECT';
      }
      final uri = Uri.parse(target.url);
      final req = await client.openUrl('HEAD', uri).timeout(timeout);
      req.followRedirects = false;
      final res = await req.close().timeout(timeout);
      await res.drain<void>().timeout(timeout);
      sw.stop();
      final status = res.statusCode;
      return ConnectivityProbeResult(
        target: target,
        ok: status < 500,
        statusCode: status,
        latencyMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      sw.stop();
      return ConnectivityProbeResult(
        target: target,
        ok: false,
        error: 'timeout',
      );
    } catch (e) {
      sw.stop();
      return ConnectivityProbeResult(
        target: target,
        ok: false,
        error: e.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<ConnectivityProbeResult>> runAll({
    required bool useLocalProxy,
    required int proxyPort,
    List<ConnectivityTarget>? targets,
    Duration timeout = const Duration(seconds: 5),
  }) {
    final list = targets ?? defaultTargets;
    return Future.wait(
      list.map(
        (t) => probeTarget(
          t,
          useLocalProxy: useLocalProxy,
          proxyPort: proxyPort,
          timeout: timeout,
        ),
      ),
    );
  }

  static Future<String> readGeneratedConfigYaml() async {
    try {
      final file = await AppPaths.file('config.yaml');
      if (!await file.exists()) return '';
      return await file.readAsString();
    } catch (_) {
      return '';
    }
  }

  static List<String> filterConfigLines(String yaml, String query) {
    final lines = yaml.split(RegExp(r'\r?\n'));
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return lines;
    return lines.where((l) => l.toLowerCase().contains(trimmed)).toList();
  }

  static String buildReport({
    required String platform,
    required bool isConnected,
    required String proxyMode,
    required String routingMode,
    required int mixedPort,
    required bool allowLan,
    required bool ipv6,
    required bool customDnsEnabled,
    required String splitTunnelMode,
    required int splitTunnelCount,
    List<ConnectivityProbeResult> probeResults = const [],
  }) {
    final buf = StringBuffer()
      ..writeln('### Axis Diagnostic Report')
      ..writeln('- Platform: $platform')
      ..writeln('- Connected: ${isConnected ? "yes" : "no"}')
      ..writeln('- Proxy mode: $proxyMode')
      ..writeln('- Routing mode: $routingMode')
      ..writeln('- Mixed port: $mixedPort')
      ..writeln('- Allow LAN: ${allowLan ? "on" : "off"}')
      ..writeln('- IPv6: ${ipv6 ? "on" : "off"}')
      ..writeln('- Custom DNS: ${customDnsEnabled ? "on" : "off"}')
      ..writeln('- Split tunneling: $splitTunnelMode ($splitTunnelCount items)');

    if (probeResults.isNotEmpty) {
      buf.writeln('- Connectivity probes:');
      for (final r in probeResults) {
        final detail = r.ok
            ? 'OK (${r.statusCode ?? '-'}, ${r.latencyMs ?? '-'} ms)'
            : 'FAIL (${r.error ?? r.statusCode ?? 'unknown'})';
        buf.writeln('  - ${r.target.label}: $detail');
      }
    }
    return buf.toString().trimRight();
  }
}
