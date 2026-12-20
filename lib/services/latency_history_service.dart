import 'server_selection_service.dart';

class LatencyTrend {
  final int latest;
  final double average;
  final int delta; // latest - previous

  const LatencyTrend({
    required this.latest,
    required this.average,
    required this.delta,
  });

  bool get improving => delta <= -10;
  bool get worsening => delta >= 10;
}

class LatencyHistoryTracker {
  final int maxSamplesPerServer;
  final Map<String, List<int>> _history = {};

  LatencyHistoryTracker({this.maxSamplesPerServer = 10});

  void record(String serverName, int? latencyMs) {
    if (latencyMs == null || latencyMs <= 0) return;
    final list = _history.putIfAbsent(serverName, () => <int>[]);
    list.add(latencyMs);
    if (list.length > maxSamplesPerServer) {
      list.removeAt(0);
    }
  }

  void recordAll(Map<String, int?> batch) {
    batch.forEach(record);
  }

  List<int> samplesFor(String serverName) =>
      List<int>.unmodifiable(_history[serverName] ?? const <int>[]);

  LatencyTrend? trendFor(String serverName) {
    final samples = _history[serverName];
    if (samples == null || samples.isEmpty) return null;
    final latest = samples.last;
    final prev = samples.length >= 2 ? samples[samples.length - 2] : latest;
    final avg = samples.reduce((a, b) => a + b) / samples.length;
    return LatencyTrend(
      latest: latest,
      average: avg,
      delta: latest - prev,
    );
  }

  void clear() => _history.clear();
}

class ProtocolFilterHelper {
  ProtocolFilterHelper._();

  static List<String> availableProtocols(Iterable<String> links) {
    final set = <String>{};
    for (final link in links) {
      final badge = ServerSelectionService.extractProtocolBadge(link);
      if (badge.isNotEmpty) set.add(badge);
    }
    return set.toList()..sort();
  }

  static bool matches(String link, String? selectedProtocol) {
    if (selectedProtocol == null || selectedProtocol.isEmpty) return true;
    return ServerSelectionService.extractProtocolBadge(link) == selectedProtocol;
  }
}
