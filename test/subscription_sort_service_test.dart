import 'package:flutter_test/flutter_test.dart';
import 'package:axis/core_service.dart';
import 'package:axis/services/subscription_sort_service.dart';

void main() {
  const s = ServerEntry(name: 'A', link: 'vless://x', isCustom: false);
  final groups = [
    const SubscriptionGroup(
      id: '1',
      name: 'Zulu',
      url: 'https://zulu.example',
      servers: [s],
      downloadBytes: 20,
      totalBytes: 100,
      lastUpdatedAt: 1000,
    ),
    const SubscriptionGroup(
      id: '2',
      name: 'Alpha',
      url: 'https://alpha.example',
      servers: [s, s, s],
      downloadBytes: 10,
      totalBytes: 50,
      lastUpdatedAt: 3000,
    ),
    const SubscriptionGroup(
      id: '3',
      name: 'Bravo',
      url: 'https://bravo.example',
      servers: [s, s],
      lastUpdatedAt: 2000,
    ),
  ];

  test('sorts by name, servers, updated, and remaining quota', () {
    expect(
      SubscriptionSortService.sort(groups, SubscriptionSortMode.name)
          .map((g) => g.name)
          .toList(),
      ['Alpha', 'Bravo', 'Zulu'],
    );
    expect(
      SubscriptionSortService.sort(groups, SubscriptionSortMode.servers)
          .map((g) => g.name)
          .toList(),
      ['Alpha', 'Bravo', 'Zulu'],
    );
    expect(
      SubscriptionSortService.sort(groups, SubscriptionSortMode.updated)
          .map((g) => g.name)
          .toList(),
      ['Alpha', 'Bravo', 'Zulu'],
    );
    expect(
      SubscriptionSortService.sort(groups, SubscriptionSortMode.remainingQuota)
          .map((g) => g.name)
          .toList(),
      ['Zulu', 'Alpha', 'Bravo'],
    );
  });

  test('filters by query and sums total servers', () {
    final filtered = SubscriptionSortService.filterByQuery(groups, 'bra');
    expect(filtered.length, 1);
    expect(filtered.first.name, 'Bravo');
    expect(SubscriptionSortService.totalServers(groups), 6);
  });
}
