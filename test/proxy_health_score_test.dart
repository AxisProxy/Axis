import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/proxy_health_score.dart';

void main() {
  test('scores stable low-latency server high and unreachable server zero', () {
    final great = ProxyHealthScore.evaluate([40, 42, 38, 40]);
    expect(great.score, greaterThan(90));
    expect(great.lossPercent, 0);

    final dead = ProxyHealthScore.evaluate([0, null, -1]);
    expect(dead.score, 0);
    expect(dead.lossPercent, 100);

    final flaky = ProxyHealthScore.evaluate([80, 0, 250, 90]);
    expect(flaky.lossPercent, 25);
    expect(flaky.score, lessThan(great.score));
  });
}
