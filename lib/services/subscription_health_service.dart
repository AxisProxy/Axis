import '../core_service.dart';

enum SubscriptionHealthLevel { ok, warning, critical }

class SubscriptionHealthStatus {
  final SubscriptionHealthLevel level;
  final double? usageRatio;
  final int? daysLeft;
  final bool isExpired;
  final bool isTrafficExhausted;

  const SubscriptionHealthStatus({
    required this.level,
    this.usageRatio,
    this.daysLeft,
    this.isExpired = false,
    this.isTrafficExhausted = false,
  });

  bool get needsAttention => level != SubscriptionHealthLevel.ok;
}

class SubscriptionHealthService {
  SubscriptionHealthService._();

  static SubscriptionHealthStatus evaluate(
    SubscriptionGroup group, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    double? usageRatio;
    int? daysLeft;
    var isExpired = false;
    var isTrafficExhausted = false;
    var level = SubscriptionHealthLevel.ok;

    final total = group.totalBytes ?? 0;
    if (total > 0) {
      usageRatio = (group.usedBytes / total).clamp(0.0, 1.0);
      if (usageRatio >= 0.98) {
        isTrafficExhausted = true;
        level = SubscriptionHealthLevel.critical;
      } else if (usageRatio >= 0.85) {
        level = SubscriptionHealthLevel.warning;
      }
    }

    final expire = group.expireTimestamp;
    if (expire != null && expire > 0) {
      final expireDt = DateTime.fromMillisecondsSinceEpoch(expire * 1000);
      final diffHours = expireDt.difference(current).inHours;
      if (expireDt.isBefore(current)) {
        isExpired = true;
        daysLeft = 0;
        level = SubscriptionHealthLevel.critical;
      } else {
        daysLeft = (diffHours / 24).ceil();
        if (daysLeft <= 3 && level == SubscriptionHealthLevel.ok) {
          level = SubscriptionHealthLevel.warning;
        }
      }
    }

    return SubscriptionHealthStatus(
      level: level,
      usageRatio: usageRatio,
      daysLeft: daysLeft,
      isExpired: isExpired,
      isTrafficExhausted: isTrafficExhausted,
    );
  }
}
