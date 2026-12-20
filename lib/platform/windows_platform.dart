import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import '../app_paths.dart';
import '../windows_service_client.dart';
import 'axis_platform.dart';

class WindowsAxisPlatform extends AxisPlatform {
  static const String _proxyBypassList =
      'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;'
      '172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;'
      '172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;'
      '192.168.*;<local>';

  Process? _mihomoProcess;
  bool _runningViaService = false;
  bool _manualStopping = false;
  bool _systemProxyEnabled = false;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;

  @override
  bool get supportsProxyModes => true;
  @override
  bool get supportsSystemService => true;
  @override
  bool get supportsSystemTray => true;
  @override
  bool get supportsAutoStart => true;
  @override
  bool get supportsStartMinimized => true;
  @override
  bool get supportsSelfUpdate => true;
  @override
  bool get supportsWindowControls => true;

  @override
  bool get isCoreRunning => _mihomoProcess != null || _runningViaService;

  @override
  Future<Color?> getSystemAccentColor() async {
    try {
      const key = r'HKCU\Software\Microsoft\Windows\DWM';
      final result = await Process.run('reg', ['query', key, '/v', 'AccentColor']);
      final output = '${result.stdout}';
      final match = RegExp(
        r'AccentColor\s+REG_DWORD\s+0x([0-9a-fA-F]+)',
      ).firstMatch(output);
      if (match == null) return null;
      final value = int.tryParse(match.group(1)!, radix: 16);
      if (value == null) return null;
      final a = (value >> 24) & 0xFF;
      final b = (value >> 16) & 0xFF;
      final g = (value >> 8) & 0xFF;
      final r = value & 0xFF;
      return Color.fromARGB(a == 0 ? 255 : a, r, g, b);
    } catch (e) {
      debugPrint('Windows accent color read failed: $e');
      return null;
    }
  }

  @override
  Future<String?> resolveMihomoBinaryPath(String dataDir) async {
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      p.join(executableDir, 'mihomo.exe'),
      p.join(dataDir, 'mihomo.exe'),
      p.join(executableDir, 'data', 'flutter_assets', 'assets', 'bin', 'mihomo.exe'),
      p.join(executableDir, 'assets', 'bin', 'mihomo.exe'),
    ];
    for (final candidate in candidates) {
      if (await File(candidate).exists()) return candidate;
    }
    return null;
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

    if (await WindowsServiceClient.isAvailable()) {
      final startedByService = await WindowsServiceClient.startMihomo(
        exePath: mihomoPath,
        dataDir: dataDir,
        configPath: configPath,
      );
      if (startedByService) {
        _runningViaService = true;
        return await waitForReady();
      }
    }

    _runningViaService = false;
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
      if (_runningViaService || await WindowsServiceClient.isAvailable()) {
        await WindowsServiceClient.stopMihomo();
      }
      _runningViaService = false;
      try {
        _mihomoProcess?.kill(ProcessSignal.sigterm);
      } catch (_) {}
      await _stdoutSub?.cancel();
      await _stderrSub?.cancel();
      _stdoutSub = null;
      _stderrSub = null;
      _mihomoProcess = null;

      try {
        await Process.run('taskkill', ['/IM', 'mihomo.exe', '/F']);
      } catch (e) {
        debugPrint('taskkill mihomo warning: $e');
      }
    } finally {
      _manualStopping = false;
    }
  }

  @override
  Future<bool> onAfterCoreStarted(String mode, {int mixedPort = 2080}) async {
    if (mode == 'Системный прокси') {
      await _setWindowsSystemProxy(enabled: true, mixedPort: mixedPort);
    } else if (_systemProxyEnabled) {
      await _setWindowsSystemProxy(enabled: false);
    }
    return true;
  }

  @override
  Future<void> onAfterCoreStopped() async {
    if (_systemProxyEnabled) {
      await _setWindowsSystemProxy(enabled: false);
    }
  }

  @override
  Future<void> cleanupStaleProxy(
    Future<bool> Function() isPortOpen, {
    int mixedPort = 2080,
  }) async {
    if (isCoreRunning) return;
    try {
      const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      final enableRes = await Process.run('reg', ['query', key, '/v', 'ProxyEnable']);
      final serverRes = await Process.run('reg', ['query', key, '/v', 'ProxyServer']);
      final isEnabled = enableRes.stdout.toString().contains('0x1');
      final isAxisProxy = serverRes.stdout.toString().contains('127.0.0.1:$mixedPort');
      if (isEnabled && isAxisProxy) {
        if (!await isPortOpen()) {
          await _setWindowsSystemProxy(enabled: false);
        }
      }
    } catch (e) {
      debugPrint('Stale proxy check error: $e');
    }
  }

  void _notifyWinInetProxyChanged() {
    try {
      final wininet = ffi.DynamicLibrary.open('wininet.dll');
      final internetSetOption = wininet.lookupFunction<
          ffi.Int32 Function(
            ffi.Pointer<ffi.Void>,
            ffi.Uint32,
            ffi.Pointer<ffi.Void>,
            ffi.Uint32,
          ),
          int Function(
            ffi.Pointer<ffi.Void>,
            int,
            ffi.Pointer<ffi.Void>,
            int,
          )>('InternetSetOptionW');
      internetSetOption(ffi.nullptr, 95, ffi.nullptr, 0);
      internetSetOption(ffi.nullptr, 39, ffi.nullptr, 0);
      internetSetOption(ffi.nullptr, 37, ffi.nullptr, 0);
    } catch (e) {
      debugPrint('WinINet InternetSetOptionW error: $e');
    }
  }

  Future<void> _setWindowsSystemProxy({
    required bool enabled,
    int mixedPort = 2080,
  }) async {
    try {
      const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      if (enabled) {
        await Future.wait([
          Process.run('reg', ['add', key, '/v', 'ProxyServer', '/t', 'REG_SZ', '/d', '127.0.0.1:$mixedPort', '/f']),
          Process.run('reg', ['add', key, '/v', 'ProxyOverride', '/t', 'REG_SZ', '/d', _proxyBypassList, '/f']),
        ]);
      }
      final res = await Process.run('reg', [
        'add',
        key,
        '/v',
        'ProxyEnable',
        '/t',
        'REG_DWORD',
        '/d',
        enabled ? '1' : '0',
        '/f',
      ]);
      if (res.exitCode != 0) {
        debugPrint('ProxyEnable=${enabled ? 1 : 0} failed: ${res.stderr}');
      }
      _systemProxyEnabled = enabled;
      _notifyWinInetProxyChanged();
    } catch (e) {
      debugPrint('System proxy update failed: $e');
    }
  }

  @override
  Future<bool> isServiceAvailable() => WindowsServiceClient.isAvailable();

  @override
  Future<bool> isServiceInstalled() => WindowsServiceClient.isServiceInstalled();

  @override
  Future<bool> installAndStartService({
    void Function(String step, double progress)? onProgress,
  }) =>
      WindowsServiceClient.installAndStartService(onProgress: onProgress);

  @override
  Future<bool> uninstallService() => WindowsServiceClient.uninstallService();

  @override
  Future<bool> isRunningAsAdmin() async {
    try {
      final result = await Process.run('net', ['session']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setAutoStart(bool enabled) async {
    final exePath = Platform.resolvedExecutable;
    const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
    if (enabled) {
      final command = ['"$exePath"', ...AppPaths.launchArgs].join(' ');
      await Process.run('reg', ['add', key, '/v', 'Axis', '/t', 'REG_SZ', '/d', command, '/f']);
    } else {
      await Process.run('reg', ['delete', key, '/v', 'Axis', '/f']);
    }
  }

  @override
  List<String> pingArgs(String host) => ['-n', '1', '-w', '2000', host];

  @override
  bool get supportsSplitTunnelManualAdd => true;

  @override
  Future<List<SplitTunnelEntry>> listSplitTunnelEntries() async {
    try {
      final res = await Process.run('tasklist', ['/FO', 'CSV', '/NH']);
      if (res.exitCode != 0) return const [];
      final lines = const LineSplitter().convert(res.stdout.toString());
      final seen = <String>{};
      const ignored = {'tasklist.exe', 'axis.exe', 'mihomo.exe', 'axis_service.exe'};
      for (final line in lines) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('"')) continue;
        final endQuote = trimmed.indexOf('"', 1);
        if (endQuote <= 1) continue;
        final exe = trimmed.substring(1, endQuote).trim();
        if (exe.isEmpty) continue;
        final lower = exe.toLowerCase();
        if (ignored.contains(lower) || !lower.endsWith('.exe')) continue;
        seen.add(exe);
      }
      final entries = seen
          .map((exe) => SplitTunnelEntry(id: exe, name: exe))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return entries;
    } catch (e) {
      debugPrint('tasklist failed: $e');
      return const [];
    }
  }

  Future<String?> _pickDialogPath(String dialogSetupPs) async {
    final escapedExe = Platform.resolvedExecutable.replaceAll("'", "''");
    final script =
        "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; "
        "Add-Type -AssemblyName System.Windows.Forms; "
        "Add-Type -AssemblyName System.Drawing; "
        "\$owner = New-Object System.Windows.Forms.Form; "
        "\$owner.TopMost = \$true; \$owner.ShowInTaskbar = \$false; "
        "try { \$owner.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon('$escapedExe') } catch {}; "
        "$dialogSetupPs "
        "if (\$dlg.ShowDialog(\$owner) -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output \$dlg.FileName }; "
        "\$owner.Dispose()";
    final res = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-STA',
      '-Command',
      script,
    ], stdoutEncoding: utf8, stderrEncoding: utf8);
    if (res.exitCode != 0) return null;
    final path = res.stdout.toString().trim();
    return path.isEmpty ? null : path;
  }

  @override
  Future<bool> saveBackupFile({
    required String suggestedName,
    required String content,
  }) async {
    try {
      final safeName = suggestedName.replaceAll(
        RegExp(r'''[\\/:*?"<>|'\r\n]'''),
        '_',
      );
      final path = await _pickDialogPath(
        "\$dlg = New-Object System.Windows.Forms.SaveFileDialog; "
        "\$dlg.Filter = 'Axis Backup (*.json)|*.json|All files (*.*)|*.*'; "
        "\$dlg.DefaultExt = 'json'; \$dlg.AddExtension = \$true; "
        "\$dlg.FileName = '$safeName';",
      );
      if (path == null) return false;
      await File(path).writeAsString(content, flush: true);
      return true;
    } catch (e) {
      debugPrint('saveBackupFile failed: $e');
      return false;
    }
  }

  @override
  Future<String?> pickBackupFile() async {
    try {
      final path = await _pickDialogPath(
        "\$dlg = New-Object System.Windows.Forms.OpenFileDialog; "
        "\$dlg.Filter = 'Axis Backup (*.json)|*.json|All files (*.*)|*.*'; "
        "\$dlg.CheckFileExists = \$true;",
      );
      if (path == null) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (e) {
      debugPrint('pickBackupFile failed: $e');
      return null;
    }
  }

  @override
  Future<String?> pickYamlFile() async {
    try {
      final path = await _pickDialogPath(
        "\$dlg = New-Object System.Windows.Forms.OpenFileDialog; "
        "\$dlg.Filter = 'Mihomo YAML (*.yaml;*.yml)|*.yaml;*.yml|All files (*.*)|*.*'; "
        "\$dlg.CheckFileExists = \$true;",
      );
      if (path == null) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (e) {
      debugPrint('pickYamlFile failed: $e');
      return null;
    }
  }

  @override
  bool get supportsOpenDataFolder => true;

  @override
  Future<bool> openDataFolder(String path) async {
    try {
      await Process.start('explorer.exe', [path], mode: ProcessStartMode.detached);
      return true;
    } catch (e) {
      debugPrint('openDataFolder failed: $e');
      return false;
    }
  }
}
