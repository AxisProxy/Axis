import '../core_service.dart';
import 'routing_rules_service.dart';

class TrafficBucket {
  final String label;
  final int connectionCount;
  final int download;
  final int upload;

  const TrafficBucket({
    required this.label,
    required this.connectionCount,
    required this.download,
    required this.upload,
  });

  int get totalBytes => download + upload;
}

class MonitorAggregator {
  MonitorAggregator._();

  static List<TrafficBucket> _aggregate(
    List<MihomoConnectionInfo> connections,
    String Function(MihomoConnectionInfo) keySelector,
  ) {
    final counts = <String, int>{};
    final downs = <String, int>{};
    final ups = <String, int>{};

    for (final conn in connections) {
      final key = keySelector(conn).trim();
      if (key.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      downs[key] = (downs[key] ?? 0) + conn.download;
      ups[key] = (ups[key] ?? 0) + conn.upload;
    }

    final buckets = counts.keys
        .map(
          (k) => TrafficBucket(
            label: k,
            connectionCount: counts[k] ?? 0,
            download: downs[k] ?? 0,
            upload: ups[k] ?? 0,
          ),
        )
        .toList()
      ..sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
    return buckets;
  }

  static List<TrafficBucket> aggregateByProcess(
    List<MihomoConnectionInfo> connections,
  ) =>
      _aggregate(connections, (c) => c.process);

  static List<TrafficBucket> aggregateByHost(
    List<MihomoConnectionInfo> connections,
  ) =>
      _aggregate(connections, (c) => c.host);

  static String buildQuickRuleForConnection({
    required String host,
    required String target,
    String? processName,
    bool byProcess = false,
  }) {
    final normalizedTarget = target.trim().toUpperCase();
    if (byProcess) {
      final proc = (processName ?? '').trim();
      if (proc.isNotEmpty) {
        return RoutingRule(
          type: 'PROCESS-NAME',
          value: proc,
          target: normalizedTarget,
        ).format();
      }
    }

    final cleanHost = host.trim();
    if (RoutingRulesService.isValidIpv4(cleanHost)) {
      return RoutingRule(
        type: 'IP-CIDR',
        value: '$cleanHost/32',
        target: normalizedTarget,
        noResolve: true,
      ).format();
    }

    return RoutingRule(
      type: 'DOMAIN-SUFFIX',
      value: cleanHost,
      target: normalizedTarget,
    ).format();
  }

  static String formatLogsForExport(List<MihomoLogEntry> logs) {
    final buf = StringBuffer();
    for (final entry in logs) {
      final t = entry.time;
      final hh = t.hour.toString().padLeft(2, '0');
      final mm = t.minute.toString().padLeft(2, '0');
      final ss = t.second.toString().padLeft(2, '0');
      buf.writeln('[$hh:$mm:$ss] [${entry.level.toUpperCase()}] ${entry.message}');
    }
    return buf.toString().trimRight();
  }
}
