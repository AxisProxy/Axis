import 'package:flutter_test/flutter_test.dart';
import 'package:axis/core_service.dart';
import 'package:axis/services/subscription_health_service.dart';

void main() {
  final baseTime = DateTime.utc(2026, 12, 20, 12, 0);

  SubscriptionGroup group({
    int? used,
    int? total,
    int? expireEpoch,
  }) =>
      SubscriptionGroup(
        id: 'g1',
        name: 'Test',
        url: 'https://example.com',
        servers: const [],
        downloadBytes: used,
        totalBytes: total,
        expireTimestamp: expireEpoch,
      );

  test('reports ok when quota and expiry are healthy', () {
    final expire = baseTime.add(const Duration(days: 15)).millisecondsSinceEpoch ~/ 1000;
    final status = SubscriptionHealthService.evaluate(
      group(used: 20, total: 100, expireEpoch: expire),
      now: baseTime,
    );
    expect(status.level, SubscriptionHealthLevel.ok);
    expect(status.needsAttention, isFalse);
    expect(status.daysLeft, 15);
  });

  test('warns when traffic >= 85% or expiring within 3 days', () {
    final highTraffic = SubscriptionHealthService.evaluate(
      group(used: 88, total: 100),
      now: baseTime,
    );
    expect(highTraffic.level, SubscriptionHealthLevel.warning);
    expect(highTraffic.isTrafficExhausted, isFalse);

    final soonExpire = baseTime.add(const Duration(hours: 48)).millisecondsSinceEpoch ~/ 1000;
    final expiring = SubscriptionHealthService.evaluate(
      group(expireEpoch: soonExpire),
      now: baseTime,
    );
    expect(expiring.level, SubscriptionHealthLevel.warning);
    expect(expiring.daysLeft, 2);
  });

  test('reports critical when expired or traffic exhausted', () {
    final exhausted = SubscriptionHealthService.evaluate(
      group(used: 99, total: 100),
      now: baseTime,
    );
    expect(exhausted.level, SubscriptionHealthLevel.critical);
    expect(exhausted.isTrafficExhausted, isTrue);

    final pastExpire = baseTime.subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final expired = SubscriptionHealthService.evaluate(
      group(expireEpoch: pastExpire),
      now: baseTime,
    );
    expect(expired.level, SubscriptionHealthLevel.critical);
    expect(expired.isExpired, isTrue);
    expect(expired.daysLeft, 0);
  });
}
