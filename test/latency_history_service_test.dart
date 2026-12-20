import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/latency_history_service.dart';

void main() {
  test('LatencyHistoryTracker records bounded samples and computes trend', () {
    final tracker = LatencyHistoryTracker(maxSamplesPerServer: 3);
    tracker.record('NL', 100);
    tracker.record('NL', 80);
    tracker.record('NL', 60);
    tracker.record('NL', 40);
    tracker.record('NL', 0); // ignored
    tracker.record('NL', null); // ignored

    expect(tracker.samplesFor('NL'), [80, 60, 40]);
    final trend = tracker.trendFor('NL');
    expect(trend, isNotNull);
    expect(trend!.latest, 40);
    expect(trend.average, 60.0);
    expect(trend.delta, -20);
    expect(trend.improving, isTrue);
    expect(trend.worsening, isFalse);

    tracker.clear();
    expect(tracker.samplesFor('NL'), isEmpty);
    expect(tracker.trendFor('NL'), isNull);
  });

  test('ProtocolFilterHelper lists sorted badges and filters links', () {
    final protocols = ProtocolFilterHelper.availableProtocols([
      'vless://a',
      'hy2://b',
      'vless://c',
      'trojan://d',
      'invalid',
    ]);
    expect(protocols, ['Hy2', 'Trojan', 'VLESS']);
    expect(ProtocolFilterHelper.matches('vless://a', null), isTrue);
    expect(ProtocolFilterHelper.matches('vless://a', 'VLESS'), isTrue);
    expect(ProtocolFilterHelper.matches('hy2://b', 'VLESS'), isFalse);
  });
}
