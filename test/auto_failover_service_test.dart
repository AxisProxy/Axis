import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/auto_failover_service.dart';

void main() {
  test('selects healthiest backup excluding current and excluded nodes', () {
    final backup = AutoFailoverService.pickBackupServer(
      currentServer: 'NL-1',
      candidates: ['NL-1', 'DE-1', 'FI-1', 'US-1'],
      excluded: {'FI-1'},
      sampleHistory: {
        'NL-1': [30, 30],
        'DE-1': [70, 75],
        'FI-1': [25, 25],
        'US-1': [250, 300],
      },
    );
    expect(backup, 'DE-1');
  });
}
