import 'dart:convert';
import 'dart:io';
import 'app_paths.dart';
import 'core_service.dart';

class BackupPreview {
  final DateTime? exportedAt;
  final String? sourcePlatform;
  final int subscriptionsCount;
  final int customServersCount;
  final bool hasRoutingRules;
  final bool hasSplitTunnel;
  final Map<String, dynamic> payload;

  const BackupPreview({
    required this.exportedAt,
    required this.sourcePlatform,
    required this.subscriptionsCount,
    required this.customServersCount,
    required this.hasRoutingRules,
    required this.hasSplitTunnel,
    required this.payload,
  });
}

class BackupService {
  static const String formatId = 'axis-backup';
  static const int currentVersion = 1;

  static String get currentPlatform => Platform.isWindows ? 'windows' : 'android';

  static String suggestedFileName() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return 'axis-backup-$y-$m-$d.json';
  }

  static Future<dynamic> _readJsonSafe(String fileName, dynamic fallback) async {
    try {
      final file = await AppPaths.file(fileName);
      if (!await file.exists()) return fallback;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return fallback;
      return jsonDecode(raw);
    } catch (_) {
      return fallback;
    }
  }

  static Future<String> buildBackupJson() async {
    final configRaw = await _readJsonSafe('config.json', <String, dynamic>{});
    final subsRaw = await _readJsonSafe('subscriptions.json', <dynamic>[]);
    final customRaw = await _readJsonSafe('custom_servers.json', <dynamic>[]);

    String? legacySub;
    try {
      final legacyFile = await AppPaths.file('sub_servers.txt');
      if (await legacyFile.exists()) {
        final content = await legacyFile.readAsString();
        if (content.trim().isNotEmpty) legacySub = content;
      }
    } catch (_) {}

    final payload = <String, dynamic>{
      'format': formatId,
      'version': currentVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'platform': currentPlatform,
      'config': configRaw is Map ? configRaw : <String, dynamic>{},
      'subscriptions': subsRaw is List ? subsRaw : <dynamic>[],
      'customServers': customRaw is List ? customRaw : <dynamic>[],
      'legacySubServers': ?legacySub,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static BackupPreview? parseBackup(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['format'] != formatId) return null;
      final version = (decoded['version'] as num?)?.toInt();
      if (version != currentVersion) return null;
      final config = decoded['config'];
      if (config is! Map) return null;

      final subs = decoded['subscriptions'];
      final custom = decoded['customServers'];
      final routing = (config['routingRules'] ?? '').toString().trim();
      final splitMode = (config['splitTunnelMode'] ?? 'off').toString();
      final exportedRaw = decoded['exportedAt']?.toString();

      return BackupPreview(
        exportedAt: exportedRaw != null ? DateTime.tryParse(exportedRaw) : null,
        sourcePlatform: decoded['platform']?.toString(),
        subscriptionsCount: subs is List ? subs.length : 0,
        customServersCount: custom is List ? custom.length : 0,
        hasRoutingRules: routing.isNotEmpty,
        hasSplitTunnel: splitMode != 'off',
        payload: decoded,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> applyBackup(
    BackupPreview preview, {
    required bool supportsProxyModes,
  }) async {
    final existingConfigRaw = await _readJsonSafe('config.json', <String, dynamic>{});
    final existingConfig = existingConfigRaw is Map<String, dynamic>
        ? existingConfigRaw
        : <String, dynamic>{};

    final nextConfig = Map<String, dynamic>.from(
      preview.payload['config'] as Map,
    );

    if (preview.sourcePlatform != null &&
        preview.sourcePlatform != currentPlatform) {
      nextConfig['splitTunnelMode'] =
          (existingConfig['splitTunnelMode'] ?? 'off').toString();
      nextConfig['splitTunnelItems'] = existingConfig['splitTunnelItems'] is List
          ? List<String>.from(existingConfig['splitTunnelItems'] as List)
          : <String>[];
    }

    if (!supportsProxyModes) {
      nextConfig['proxyMode'] = CoreService.modeProxy;
    }

    final configFile = await AppPaths.file('config.json');
    await configFile.writeAsString(jsonEncode(nextConfig), flush: true);

    final subs = preview.payload['subscriptions'];
    if (subs is List) {
      final subsFile = await AppPaths.file('subscriptions.json');
      await subsFile.writeAsString(jsonEncode(subs), flush: true);
    }

    final custom = preview.payload['customServers'];
    if (custom is List) {
      final customFile = await AppPaths.file('custom_servers.json');
      await customFile.writeAsString(jsonEncode(custom), flush: true);
    }

    final legacyFile = await AppPaths.file('sub_servers.txt');
    final legacy = preview.payload['legacySubServers'];
    if (legacy is String && legacy.trim().isNotEmpty) {
      await legacyFile.writeAsString(legacy, flush: true);
    } else if (await legacyFile.exists()) {
      await legacyFile.delete();
    }
  }
}
