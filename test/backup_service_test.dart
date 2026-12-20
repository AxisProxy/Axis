import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:axis/backup_service.dart';

void main() {
  group('BackupService.suggestedFileName', () {
    test('matches expected dated json pattern', () {
      final name = BackupService.suggestedFileName();
      expect(
        RegExp(r'^axis-backup-\d{4}-\d{2}-\d{2}\.json$').hasMatch(name),
        isTrue,
        reason: 'Unexpected suggested file name: $name',
      );
    });
  });

  group('BackupService.parseBackup', () {
    test('parses valid v1 backup payload', () {
      final payload = jsonEncode({
        'format': BackupService.formatId,
        'version': BackupService.currentVersion,
        'exportedAt': '2026-12-20T12:34:56.000Z',
        'platform': 'windows',
        'config': {
          'language': 'ru',
          'routingRules': 'DOMAIN-SUFFIX,example.com,DIRECT',
          'splitTunnelMode': 'bypass',
          'splitTunnelItems': ['chrome.exe'],
        },
        'subscriptions': [
          {'id': 'sub-1', 'name': 'Main'},
          {'id': 'sub-2', 'name': 'Backup'},
        ],
        'customServers': [
          {'name': 'Custom 1', 'link': 'vless://example'},
        ],
      });

      final preview = BackupService.parseBackup(payload);
      expect(preview, isNotNull);
      expect(preview!.exportedAt, DateTime.utc(2026, 12, 20, 12, 34, 56));
      expect(preview.sourcePlatform, 'windows');
      expect(preview.subscriptionsCount, 2);
      expect(preview.customServersCount, 1);
      expect(preview.hasRoutingRules, isTrue);
      expect(preview.hasSplitTunnel, isTrue);
    });

    test('handles empty routing rules and off split tunnel', () {
      final payload = jsonEncode({
        'format': BackupService.formatId,
        'version': BackupService.currentVersion,
        'config': {
          'routingRules': '   ',
          'splitTunnelMode': 'off',
        },
        'subscriptions': [],
        'customServers': [],
      });

      final preview = BackupService.parseBackup(payload);
      expect(preview, isNotNull);
      expect(preview!.exportedAt, isNull);
      expect(preview.sourcePlatform, isNull);
      expect(preview.subscriptionsCount, 0);
      expect(preview.customServersCount, 0);
      expect(preview.hasRoutingRules, isFalse);
      expect(preview.hasSplitTunnel, isFalse);
    });

    test('rejects malformed JSON', () {
      expect(BackupService.parseBackup('{not valid json'), isNull);
    });

    test('rejects wrong format', () {
      final payload = jsonEncode({
        'format': 'other-app',
        'version': BackupService.currentVersion,
        'config': {},
      });
      expect(BackupService.parseBackup(payload), isNull);
    });

    test('rejects unsupported version', () {
      final payload = jsonEncode({
        'format': BackupService.formatId,
        'version': 999,
        'config': {},
      });
      expect(BackupService.parseBackup(payload), isNull);
    });

    test('rejects missing config map', () {
      final payload = jsonEncode({
        'format': BackupService.formatId,
        'version': BackupService.currentVersion,
      });
      expect(BackupService.parseBackup(payload), isNull);

      final badConfig = jsonEncode({
        'format': BackupService.formatId,
        'version': BackupService.currentVersion,
        'config': ['not', 'a', 'map'],
      });
      expect(BackupService.parseBackup(badConfig), isNull);
    });
  });
}
