import 'proxy_health_score.dart';

class AutoFailoverService {
  AutoFailoverService._();

  static String? pickBackupServer({
    required String? currentServer,
    required Iterable<String> candidates,
    required Map<String, List<int?>> sampleHistory,
    Set<String> excluded = const {},
  }) {
    String? bestName;
    var bestScore = 0;

    for (final name in candidates) {
      if (name == currentServer || excluded.contains(name)) continue;
      final samples = sampleHistory[name];
      if (samples == null || samples.isEmpty) continue;
      final score = ProxyHealthScore.evaluate(samples).score;
      if (score > bestScore) {
        bestScore = score;
        bestName = name;
      }
    }
    return bestName;
  }
}
