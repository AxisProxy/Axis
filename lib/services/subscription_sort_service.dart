import '../core_service.dart';

enum SubscriptionSortMode { name, servers, updated, remainingQuota }

class SubscriptionSortService {
  SubscriptionSortService._();

  static List<SubscriptionGroup> sort(
    List<SubscriptionGroup> groups,
    SubscriptionSortMode mode,
  ) {
    final copy = [...groups];
    switch (mode) {
      case SubscriptionSortMode.name:
        copy.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case SubscriptionSortMode.servers:
        copy.sort((a, b) => b.servers.length.compareTo(a.servers.length));
      case SubscriptionSortMode.updated:
        copy.sort(
          (a, b) => (b.lastUpdatedAt ?? 0).compareTo(a.lastUpdatedAt ?? 0),
        );
      case SubscriptionSortMode.remainingQuota:
        int remaining(SubscriptionGroup g) {
          final total = g.totalBytes ?? 0;
          if (total <= 0) return -1;
          final left = total - g.usedBytes;
          return left < 0 ? 0 : left;
        }
        copy.sort((a, b) => remaining(b).compareTo(remaining(a)));
    }
    return copy;
  }

  static List<SubscriptionGroup> filterByQuery(
    List<SubscriptionGroup> groups,
    String query,
  ) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return groups;
    return groups.where((g) {
      return g.name.toLowerCase().contains(trimmed) ||
          g.url.toLowerCase().contains(trimmed);
    }).toList();
  }

  static int totalServers(Iterable<SubscriptionGroup> groups) {
    var sum = 0;
    for (final g in groups) {
      sum += g.servers.length;
    }
    return sum;
  }
}
