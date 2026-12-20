import 'dart:math' as math;

class ProxyHealthScore {
  final int score; // 0..100
  final double averageMs;
  final double jitterMs;
  final double lossPercent;

  const ProxyHealthScore({
    required this.score,
    required this.averageMs,
    required this.jitterMs,
    required this.lossPercent,
  });

  static ProxyHealthScore evaluate(List<int?> samples) {
    if (samples.isEmpty) {
      return const ProxyHealthScore(
        score: 0,
        averageMs: 0,
        jitterMs: 0,
        lossPercent: 100,
      );
    }

    final valid = samples.where((v) => v != null && v > 0).cast<int>().toList();
    final loss = ((samples.length - valid.length) / samples.length) * 100.0;
    if (valid.isEmpty) {
      return ProxyHealthScore(
        score: 0,
        averageMs: 0,
        jitterMs: 0,
        lossPercent: loss,
      );
    }

    final avg = valid.reduce((a, b) => a + b) / valid.length;
    double jitter = 0;
    if (valid.length >= 2) {
      var diffSum = 0.0;
      for (var i = 1; i < valid.length; i++) {
        diffSum += (valid[i] - valid[i - 1]).abs();
      }
      jitter = diffSum / (valid.length - 1);
    }

    final latencyPenalty = (avg / 10.0).clamp(0.0, 45.0);
    final jitterPenalty = (jitter / 4.0).clamp(0.0, 20.0);
    final lossPenalty = (loss * 0.8).clamp(0.0, 80.0);
    final score = math.max(0, (100.0 - latencyPenalty - jitterPenalty - lossPenalty).round());

    return ProxyHealthScore(
      score: score,
      averageMs: avg,
      jitterMs: jitter,
      lossPercent: loss,
    );
  }
}
