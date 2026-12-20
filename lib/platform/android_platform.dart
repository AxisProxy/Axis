import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'axis_platform.dart';

class AndroidAxisPlatform extends AxisPlatform {
  static const MethodChannel _nativeChannel = MethodChannel('axis/native');

  bool _coreRunning = false;
  String? _activeServerName;
  String _splitMode = 'off';
  List<String> _splitPackages = const [];

  @override
  bool get supportsProxyModes => false;
  @override
  bool get supportsSystemService => false;
  @override
  bool get supportsSystemTray => false;
  @override
  bool get supportsAutoStart => false;
  @override
  bool get supportsStartMinimized => false;
  @override
  bool get supportsSelfUpdate => true;
  @override
  bool get supportsWindowControls => false;
  @override
  bool get supportsQrScanner => true;

  @override
  bool get isCoreRunning => _coreRunning;

  @override
  Future<Color?> getSystemAccentColor() async {
    try {
      final argb = await _nativeChannel.invokeMethod<int>('getSystemAccentColor');
      return argb != null ? Color(argb) : null;
    } catch (e) {
      debugPrint('Monet accent read failed: $e');
      return null;
    }
  }

  @override
  Future<String?> resolveMihomoBinaryPath(String dataDir) async {
    try {
      final nativeLibDir = await _nativeChannel.invokeMethod<String>('getNativeLibDir');
      if (nativeLibDir != null && nativeLibDir.isNotEmpty) {
        final candidate = p.join(nativeLibDir, 'libmihomo.so');
        if (await File(candidate).exists()) return candidate;
      }
    } catch (e) {
      debugPrint('getNativeLibDir failed: $e');
    }
    final fallback = p.join(dataDir, 'libmihomo.so');
    return await File(fallback).exists() ? fallback : null;
  }

  @override
  Future<bool> startCoreProcess({
    required String mihomoPath,
    required String dataDir,
    required String configPath,
    required Future<bool> Function() waitForReady,
    required void Function(int exitCode) onUnexpectedExit,
    void Function(String line)? onStdout,
    void Function(String line)? onStderr,
  }) async {
    await stopCoreProcess();

    try {
      final started = await _nativeChannel.invokeMethod<bool>('startVpn', {
            'mihomoPath': mihomoPath,
            'dataDir': dataDir,
            'configPath': configPath,
            if (_activeServerName != null && _activeServerName!.isNotEmpty)
              'serverName': _activeServerName,
            'splitMode': _splitMode,
            'splitPackages': _splitPackages,
          }) ??
          false;
      if (!started) return false;
    } catch (e) {
      debugPrint('startVpn failed: $e');
      return false;
    }

    _coreRunning = true;
    final ready = await waitForReady();
    _coreRunning = ready;
    return ready;
  }

  @override
  Future<void> stopCoreProcess() async {
    _coreRunning = false;
    try {
      await _nativeChannel.invokeMethod('stopVpn');
    } catch (e) {
      debugPrint('stopVpn failed: $e');
    }
  }

  @override
  Future<bool> onAfterCoreStarted(String mode, {int mixedPort = 2080}) async {
    // AxisVpnService starts Mihomo first and then establishes TUN.
    for (var i = 0; i < 15; i++) {
      if (await isVpnOrCoreAlive()) {
        _coreRunning = true;
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  @override
  Future<void> onAfterCoreStopped() async {
    await stopCoreProcess();
  }

  @override
  Future<bool> isVpnOrCoreAlive() async {
    try {
      final vpnAlive =
          await _nativeChannel.invokeMethod<bool>('isVpnRunning') ?? false;
      _coreRunning = vpnAlive;
      return vpnAlive;
    } catch (_) {
      return _coreRunning;
    }
  }

  @override
  Future<DateTime?> getConnectedSince() async {
    try {
      final ms = await _nativeChannel.invokeMethod<int>('getVpnStartTime');
      return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> updateActiveServer(String? serverName) async {
    final trimmed = serverName?.trim();
    _activeServerName = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (_activeServerName == null) return;
    try {
      await _nativeChannel.invokeMethod('updateNotification', {
        'serverName': _activeServerName,
      });
    } catch (_) {}
  }

  @override
  Future<List<SplitTunnelEntry>> listSplitTunnelEntries() async {
    try {
      final raw = await _nativeChannel.invokeListMethod<dynamic>('getInstalledApps');
      if (raw == null) return const [];
      final entries = <SplitTunnelEntry>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final pkg = (item['packageName'] ?? '').toString().trim();
        if (pkg.isEmpty) continue;
        final label = (item['label'] ?? pkg).toString().trim();
        final isSystem = item['isSystem'] == true;
        final iconRaw = item['icon'];
        final icon = iconRaw is Uint8List ? iconRaw : null;
        entries.add(SplitTunnelEntry(
          id: pkg,
          name: label.isEmpty ? pkg : label,
          isSystem: isSystem,
          icon: icon,
        ));
      }
      entries.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return entries;
    } catch (e) {
      debugPrint('getInstalledApps failed: $e');
      return const [];
    }
  }

  @override
  Future<void> updateSplitTunnelConfig(String mode, List<String> items) async {
    _splitMode = mode;
    _splitPackages = List<String>.from(items);
    try {
      await _nativeChannel.invokeMethod('setSplitTunnelConfig', {
        'mode': _splitMode,
        'packages': _splitPackages,
      });
    } catch (e) {
      debugPrint('setSplitTunnelConfig failed: $e');
    }
  }

  @override
  Future<String?> scanQrCode() async {
    try {
      final raw = await _nativeChannel.invokeMethod<String>('scanQrCode');
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (e) {
      debugPrint('scanQrCode failed: $e');
      return null;
    }
  }

  @override
  Future<bool> saveBackupFile({
    required String suggestedName,
    required String content,
  }) async {
    try {
      return await _nativeChannel.invokeMethod<bool>('saveBackupFile', {
            'suggestedName': suggestedName,
            'content': content,
          }) ??
          false;
    } catch (e) {
      debugPrint('saveBackupFile failed: $e');
      return false;
    }
  }

  @override
  Future<String?> pickBackupFile() async {
    try {
      final raw = await _nativeChannel.invokeMethod<String>('pickBackupFile');
      return (raw == null || raw.isEmpty) ? null : raw;
    } catch (e) {
      debugPrint('pickBackupFile failed: $e');
      return null;
    }
  }

  @override
  List<String> pingArgs(String host) => ['-c', '1', '-W', '2', host];
}