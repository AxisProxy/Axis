class CoreRestartPolicy {
  final List<Duration> backoffSteps;
  final Duration resetWindow;
  final int maxAttempts;

  const CoreRestartPolicy({
    this.backoffSteps = const [
      Duration(milliseconds: 250),
      Duration(milliseconds: 750),
      Duration(seconds: 2),
      Duration(seconds: 5),
    ],
    this.resetWindow = const Duration(minutes: 2),
    this.maxAttempts = 4,
  });

  int nextAttemptCount({
    required int currentAttempts,
    required DateTime? lastAttempt,
    required DateTime now,
  }) {
    if (lastAttempt != null && now.difference(lastAttempt) > resetWindow) {
      return 1;
    }
    return currentAttempts + 1;
  }

  bool canRestart(int attemptCount) => attemptCount <= maxAttempts;

  Duration delayForAttempt(int attemptCount) {
    if (attemptCount <= 1) return backoffSteps.first;
    final idx = attemptCount - 1;
    if (idx >= backoffSteps.length) return backoffSteps.last;
    return backoffSteps[idx];
  }
}
