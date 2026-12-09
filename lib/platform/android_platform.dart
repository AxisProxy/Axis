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
  bool get supportsSelfUpdate => false;
  @override
  bool get supportsWindowControls => false;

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
  Future<bool> onAfterCoreStarted(String mode) async {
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
  List<String> pingArgs(String host) => ['-c', '1', '-W', '2', host];
}