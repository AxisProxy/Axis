import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'axis_platform.dart';

class AndroidAxisPlatform extends AxisPlatform {
  static const MethodChannel _nativeChannel = MethodChannel('axis/native');

  Process? _mihomoProcess;
  bool _manualStopping = false;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;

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
  bool get isCoreRunning => _mihomoProcess != null;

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

    final proc = await Process.start(
      mihomoPath,
      ['-d', dataDir, '-f', configPath],
      runInShell: false,
    );
    _mihomoProcess = proc;

    proc.exitCode.then((code) {
      if (_mihomoProcess != proc) return;
      _mihomoProcess = null;
      if (!_manualStopping) {
        onUnexpectedExit(code);
      }
    });

    _stdoutSub = proc.stdout.transform(utf8.decoder).listen((data) {
      onStdout?.call(data);
    });
    _stderrSub = proc.stderr.transform(utf8.decoder).listen((data) {
      onStderr?.call(data);
    });

    return await waitForReady();
  }

  @override
  Future<void> stopCoreProcess() async {
    _manualStopping = true;
    try {
      try {
        _mihomoProcess?.kill(ProcessSignal.sigterm);
      } catch (_) {}
      await _stdoutSub?.cancel();
      await _stderrSub?.cancel();
      _stdoutSub = null;
      _stderrSub = null;
      _mihomoProcess = null;
    } finally {
      _manualStopping = false;
    }
  }

  @override
  Future<bool> onAfterCoreStarted(String mode) async {
    try {
      return await _nativeChannel.invokeMethod<bool>('startVpn') ?? false;
    } catch (e) {
      debugPrint('startVpn failed: $e');
      return false;
    }
  }

  @override
  Future<void> onAfterCoreStopped() async {
    try {
      await _nativeChannel.invokeMethod('stopVpn');
    } catch (e) {
      debugPrint('stopVpn failed: $e');
    }
  }

  @override
  Future<bool> isVpnOrCoreAlive() async {
    try {
      final vpnAlive = await _nativeChannel.invokeMethod<bool>('isVpnRunning') ?? false;
      return vpnAlive && isCoreRunning;
    } catch (_) {
      return isCoreRunning;
    }
  }

  @override
  List<String> pingArgs(String host) => ['-c', '1', '-W', '2', host];
}
