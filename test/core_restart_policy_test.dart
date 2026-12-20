import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/core_restart_policy.dart';

void main() {
  const policy = CoreRestartPolicy();

  test('applies progressive backoff and caps at final step', () {
    expect(policy.delayForAttempt(1), const Duration(milliseconds: 250));
    expect(policy.delayForAttempt(2), const Duration(milliseconds: 750));
    expect(policy.delayForAttempt(3), const Duration(seconds: 2));
    expect(policy.delayForAttempt(4), const Duration(seconds: 5));
    expect(policy.delayForAttempt(10), const Duration(seconds: 5));
  });

  test('resets attempt count after resetWindow and enforces maxAttempts', () {
    final t0 = DateTime(2026, 12, 20, 12, 0);
    expect(
      policy.nextAttemptCount(
        currentAttempts: 3,
        lastAttempt: t0,
        now: t0.add(const Duration(seconds: 30)),
      ),
      4,
    );
    expect(
      policy.nextAttemptCount(
        currentAttempts: 4,
        lastAttempt: t0,
        now: t0.add(const Duration(minutes: 3)),
      ),
      1,
    );
    expect(policy.canRestart(4), isTrue);
    expect(policy.canRestart(5), isFalse);
  });
}
