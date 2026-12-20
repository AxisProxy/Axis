import 'package:flutter_test/flutter_test.dart';
import 'package:axis/core_service.dart';
import 'package:axis/services/monitor_aggregator.dart';

void main() {
  final sampleConnections = [
    const MihomoConnectionInfo(
      id: '1',
      host: 'a.example.com',
      port: '443',
      network: 'tcp',
      process: 'chrome.exe',
      chains: ['PROXY'],
      rule: 'MATCH',
      upload: 100,
      download: 900,
    ),
    const MihomoConnectionInfo(
      id: '2',
      host: 'b.example.com',
      port: '443',
      network: 'tcp',
      process: 'chrome.exe',
      chains: ['PROXY'],
      rule: 'MATCH',
      upload: 200,
      download: 1800,
    ),
    const MihomoConnectionInfo(
      id: '3',
      host: 'a.example.com',
      port: '443',
      network: 'udp',
      process: 'discord.exe',
      chains: ['DIRECT'],
      rule: 'DOMAIN-SUFFIX',
      upload: 500,
      download: 3500,
    ),
  ];

  group('MonitorAggregator', () {
    test('aggregates traffic by process sorted descending by totalBytes', () {
      final buckets = MonitorAggregator.aggregateByProcess(sampleConnections);
      expect(buckets.length, 2);
      expect(buckets[0].label, 'discord.exe');
      expect(buckets[0].connectionCount, 1);
      expect(buckets[0].totalBytes, 4000);
      expect(buckets[1].label, 'chrome.exe');
      expect(buckets[1].connectionCount, 2);
      expect(buckets[1].totalBytes, 3000);
    });

    test('aggregates traffic by host sorted descending by totalBytes', () {
      final buckets = MonitorAggregator.aggregateByHost(sampleConnections);
      expect(buckets.length, 2);
      expect(buckets[0].label, 'a.example.com');
      expect(buckets[0].connectionCount, 2);
      expect(buckets[0].totalBytes, 5000);
      expect(buckets[1].label, 'b.example.com');
      expect(buckets[1].totalBytes, 2000);
    });

    test('builds domain, IPv4 CIDR, and process quick rules', () {
      expect(
        MonitorAggregator.buildQuickRuleForConnection(
          host: 'openai.com',
          target: 'proxy',
        ),
        'DOMAIN-SUFFIX,openai.com,PROXY',
      );
      expect(
        MonitorAggregator.buildQuickRuleForConnection(
          host: '1.1.1.1',
          target: 'DIRECT',
        ),
        'IP-CIDR,1.1.1.1/32,DIRECT,no-resolve',
      );
      expect(
        MonitorAggregator.buildQuickRuleForConnection(
          host: 'example.com',
          processName: 'steam.exe',
          target: 'DIRECT',
          byProcess: true,
        ),
        'PROCESS-NAME,steam.exe,DIRECT',
      );
    });

    test('formats logs for export with HH:mm:ss timestamps', () {
      final logs = [
        MihomoLogEntry(
          level: 'info',
          message: 'connected',
          time: DateTime(2026, 12, 20, 9, 5, 3),
        ),
        MihomoLogEntry(
          level: 'error',
          message: 'timeout',
          time: DateTime(2026, 12, 20, 21, 14, 59),
        ),
      ];
      expect(
        MonitorAggregator.formatLogsForExport(logs),
        '[09:05:03] [INFO] connected\n[21:14:59] [ERROR] timeout',
      );
    });
  });
}
