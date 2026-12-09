import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'app_paths.dart';

class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String releaseNotes;
  final String releaseUrl;
  final String? downloadUrl;
  final int? assetSizeBytes;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.releaseUrl,
    this.downloadUrl,
    this.assetSizeBytes,
  });
}

class UpdateCheckResult {
  final bool hasUpdate;
  final AppUpdateInfo? info;
  final String? error;

  const UpdateCheckResult({
    required this.hasUpdate,
    this.info,
    this.error,
  });
}

typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

typedef _HeapAllocNative = Pointer<Uint8> Function(IntPtr hHeap, Uint32 dwFlags, IntPtr dwBytes);
typedef _HeapAllocDart = Pointer<Uint8> Function(int hHeap, int dwFlags, int dwBytes);

typedef _HeapFreeNative = Int32 Function(IntPtr hHeap, Uint32 dwFlags, Pointer<Uint8> lpMem);
typedef _HeapFreeDart = int Function(int hHeap, int dwFlags, Pointer<Uint8> lpMem);

typedef _ShellExecuteWNative = IntPtr Function(
  Pointer<Void> hwnd,
  Pointer<Uint16> lpOperation,
  Pointer<Uint16> lpFile,
  Pointer<Uint16> lpParameters,
  Pointer<Uint16> lpDirectory,
  Int32 nShowCmd,
);
typedef _ShellExecuteWDart = int Function(
  Pointer<Void> hwnd,
  Pointer<Uint16> lpOperation,
  Pointer<Uint16> lpFile,
  Pointer<Uint16> lpParameters,
  Pointer<Uint16> lpDirectory,
  int nShowCmd,
);

enum UpdateApplyStatus { started, permissionRequired, failed }

class UpdateDownloadState {
  final AppUpdateInfo info;
  final bool isRunning;
  final String stage;
  final double progress;
  final UpdateApplyStatus? result;

  const UpdateDownloadState({
    required this.info,
    required this.isRunning,
    required this.stage,
    required this.progress,
    this.result,
  });
}

/// Checks GitHub Releases (`hrdcoreee/axis`) and performs self-update on Windows & Android.
class UpdaterService {
  static const MethodChannel _nativeChannel = MethodChannel('axis/native');
  static const String _latestReleaseApi =
      'https://api.github.com/repos/hrdcoreee/axis/releases/latest';
  static final ValueNotifier<UpdateDownloadState?> activeDownload =
      ValueNotifier<UpdateDownloadState?>(null);

  static String _normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    return v.split('+').first.split('-').first.trim();
  }

  static bool isNewerVersion(String latestRaw, String currentRaw) {
    final latestParts = _normalizeVersion(latestRaw)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final currentParts = _normalizeVersion(currentRaw)
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final maxLen = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;
    for (var i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static Future<UpdateCheckResult> checkForUpdates() async {
    try {
      final pkg = await PackageInfo.fromPlatform();
      final currentVersion = pkg.version.isNotEmpty ? pkg.version : '2.0.0';

      final res = await http
          .get(
            Uri.parse(_latestReleaseApi),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Axis/$currentVersion',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) {
        return UpdateCheckResult(
          hasUpdate: false,
          error: 'GitHub API HTTP ${res.statusCode}',
        );
      }

      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic>) {
        return const UpdateCheckResult(
          hasUpdate: false,
          error: 'Invalid release response',
        );
      }

      final tagName = (data['tag_name'] ?? '').toString().trim();
      final latestVersion = _normalizeVersion(tagName);
      if (latestVersion.isEmpty) {
        return const UpdateCheckResult(
          hasUpdate: false,
          error: 'Missing tag_name',
        );
      }

      final releaseUrl =
          (data['html_url'] ?? 'https://github.com/hrdcoreee/axis/releases')
              .toString();
      final notes = (data['body'] ?? '').toString().trim();

      String? downloadUrl;
      int? assetSize;
      final assets = data['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is! Map) continue;
          final name = (item['name'] ?? '').toString().toLowerCase();
          final url = (item['browser_download_url'] ?? '').toString();
          final rawSize = item['size'];
          final size = rawSize is int ? rawSize : null;
          if (Platform.isAndroid) {
            if (!name.endsWith('.apk')) continue;
            final isPreferred =
                name.contains('universal') || name.contains('android');
            if (isPreferred || downloadUrl == null) {
              downloadUrl = url;
              assetSize = size;
              if (name.contains('universal') || name == 'axis-android.apk') {
                break;
              }
            }
          } else {
            if (!name.endsWith('.zip')) continue;
            final isWin = name.contains('windows') || name.contains('win64');
            if (isWin || downloadUrl == null) {
              downloadUrl = url;
              assetSize = size;
              if (isWin) break;
            }
          }
        }
      }

      final hasUpdate = isNewerVersion(latestVersion, currentVersion);
      return UpdateCheckResult(
        hasUpdate: hasUpdate,
        info: AppUpdateInfo(
          currentVersion: currentVersion,
          latestVersion: latestVersion,
          tagName: tagName,
          releaseNotes: notes,
          releaseUrl: releaseUrl,
          downloadUrl: downloadUrl,
          assetSizeBytes: assetSize,
        ),
      );
    } catch (e) {
      debugPrint('Update check error: $e');
      return UpdateCheckResult(hasUpdate: false, error: e.toString());
    }
  }

  static Future<bool> _downloadToFile(
    AppUpdateInfo info,
    File targetFile,
    void Function(String stage, double progress) onProgress, {
    String? androidNotifTitle,
  }) async {
    if (await targetFile.exists() && info.assetSizeBytes != null) {
      final existingLen = await targetFile.length();
      if (existingLen == info.assetSizeBytes) {
        onProgress('downloading', 0.85);
        return true;
      }
    }

    final client = http.Client();
    IOSink? sink;
    var lastNotifPercent = -10;
    var lastNotifAt = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      onProgress('downloading', 0.05);
      if (Platform.isAndroid && androidNotifTitle != null) {
        unawaited(_showAndroidProgress(androidNotifTitle, '0%', 0, true));
      }
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final req = http.Request('GET', Uri.parse(info.downloadUrl!));
      req.headers['User-Agent'] = 'Axis/${info.currentVersion}';
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 20));
      if (streamed.statusCode != 200) {
        return false;
      }

      final total = streamed.contentLength ?? info.assetSizeBytes ?? 0;
      var received = 0;
      sink = targetFile.openWrite();
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final ratio = 0.05 + (received / total) * 0.80;
          onProgress('downloading', ratio.clamp(0.05, 0.85));
          if (Platform.isAndroid && androidNotifTitle != null) {
            final pct = ((received / total) * 100).round().clamp(0, 100);
            final now = DateTime.now();
            if (pct - lastNotifPercent >= 2 ||
                now.difference(lastNotifAt).inMilliseconds >= 350) {
              lastNotifPercent = pct;
              lastNotifAt = now;
              unawaited(
                _showAndroidProgress(androidNotifTitle, '$pct%', pct, false),
              );
            }
          }
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return true;
    } finally {
      await sink?.close();
      client.close();
    }
  }

  static Future<void> _showAndroidProgress(
    String title,
    String text,
    int progress,
    bool indeterminate,
  ) async {
    try {
      await _nativeChannel.invokeMethod('showUpdateProgress', {
        'title': title,
        'text': text,
        'progress': progress,
        'indeterminate': indeterminate,
      });
    } catch (_) {}
  }

  /// Downloads the release package and applies the update on Windows or Android.
  static Future<UpdateApplyStatus> downloadAndApplyUpdate(
    AppUpdateInfo info, {
    required void Function(String stage, double progress) onProgress,
    required Future<void> Function() beforeExit,
    String? androidNotifTitle,
    String? androidReadyTitle,
    String? androidReadyBody,
  }) async {
    if (info.downloadUrl == null) return UpdateApplyStatus.failed;
    if (activeDownload.value?.isRunning == true) {
      return UpdateApplyStatus.started;
    }

    void emit(String stage, double p) {
      activeDownload.value = UpdateDownloadState(
        info: info,
        isRunning: true,
        stage: stage,
        progress: p,
      );
      onProgress(stage, p);
    }

    if (Platform.isAndroid) {
      final res = await _downloadAndInstallAndroid(
        info,
        onProgress: emit,
        notifTitle: androidNotifTitle ?? 'Axis v${info.latestVersion}',
        readyTitle: androidReadyTitle ?? 'Axis v${info.latestVersion}',
        readyBody: androidReadyBody ?? 'Tap to install',
      );
      activeDownload.value = UpdateDownloadState(
        info: info,
        isRunning: false,
        stage: 'done',
        progress: 1.0,
        result: res,
      );
      return res;
    }
    if (!Platform.isWindows) return UpdateApplyStatus.failed;

    try {
      final tempDir = Directory.systemTemp;
      final zipFile = File(
        p.join(tempDir.path, 'axis_update_${info.latestVersion}.zip'),
      );
      final downloaded = await _downloadToFile(info, zipFile, emit);
      if (!downloaded) {
        activeDownload.value = null;
        return UpdateApplyStatus.failed;
      }

      emit('installing', 0.92);
      final exePath = Platform.resolvedExecutable;
      final installDir = File(exePath).parent.path;
      final extractDir = p.join(
        tempDir.path,
        'axis_update_extract_${info.latestVersion}',
      );
      final scriptFile = File(p.join(tempDir.path, 'axis_updater.ps1'));
      final argsJoined = AppPaths.launchArgs
          .map((a) => "'${a.replaceAll("'", "''")}'")
          .join(', ');
      final startProcessArgs = argsJoined.isEmpty
          ? ''
          : "-ArgumentList @($argsJoined)";

      final escZip = zipFile.path.replaceAll("'", "''");
      final escExtract = extractDir.replaceAll("'", "''");
      final escInstall = installDir.replaceAll("'", "''");
      final escExe = exePath.replaceAll("'", "''");
      final escSelf = scriptFile.path.replaceAll("'", "''");
      final escLog = p.join(tempDir.path, 'axis_updater.log').replaceAll("'", "''");

      final psScript = '''
\$ErrorActionPreference = 'Stop'
\$logPath = '$escLog'
try {
  \$targetPid = $pid
  for (\$i = 0; \$i -lt 40; \$i++) {
    if (-not (Get-Process -Id \$targetPid -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 250
  }
  Start-Sleep -Milliseconds 350

  Get-Process -Name 'mihomo' -ErrorAction SilentlyContinue |
    Where-Object { \$_.Path -and \$_.Path.StartsWith('$escInstall', [System.StringComparison]::OrdinalIgnoreCase) } |
    Stop-Process -Force -ErrorAction SilentlyContinue

  if (Test-Path '$escExtract') {
    Remove-Item -Path '$escExtract' -Recurse -Force
  }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory('$escZip', '$escExtract')

  \$sourceRoot = '$escExtract'
  \$topItems = Get-ChildItem -Path \$sourceRoot
  if (\$topItems.Count -eq 1 -and \$topItems[0].PSIsContainer) {
    \$sourceRoot = \$topItems[0].FullName
  }

  for (\$attempt = 0; \$attempt -lt 8; \$attempt++) {
    try {
      Copy-Item -Path (Join-Path \$sourceRoot '*') -Destination '$escInstall' -Recurse -Force
      break
    } catch {
      if (\$attempt -eq 7) { throw }
      Start-Sleep -Milliseconds 500
    }
  }

  Remove-Item -Path '$escZip' -Force -ErrorAction SilentlyContinue
  Remove-Item -Path '$escExtract' -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -Path \$logPath -Force -ErrorAction SilentlyContinue
  Remove-Item -Path '$escSelf' -Force -ErrorAction SilentlyContinue
} catch {
  \$_ | Out-File -FilePath \$logPath -Encoding UTF8 -Force
} finally {
  if (Test-Path '$escExe') {
    Start-Process -FilePath '$escExe' -WorkingDirectory '$escInstall' -WindowStyle Normal $startProcessArgs
  }
}
''';
      // Windows PowerShell 5.1 reads UTF-8 without BOM using the system ANSI
      // codepage, which corrupts non-ASCII paths (e.g. Cyrillic usernames).
      final bomBytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(psScript)];
      await scriptFile.writeAsBytes(bomBytes, flush: true);

      final needsElevation = !_isDirectoryWritable(installDir);
      final systemRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final psExe = p.join(
        systemRoot,
        'System32',
        'WindowsPowerShell',
        'v1.0',
        'powershell.exe',
      );
      final psPath = File(psExe).existsSync() ? psExe : 'powershell.exe';

      emit('installing', 1.0);
      await beforeExit();

      final launched = _launchDetachedViaShell(
        psPath,
        '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "${scriptFile.path}"',
        elevate: needsElevation,
      );
      if (!launched) {
        activeDownload.value = null;
        return UpdateApplyStatus.failed;
      }
      await Future.delayed(const Duration(milliseconds: 200));
      exit(0);
    } catch (e) {
      debugPrint('downloadAndApplyUpdate error: $e');
      activeDownload.value = null;
      return UpdateApplyStatus.failed;
    }
  }

  static Future<UpdateApplyStatus> _downloadAndInstallAndroid(
    AppUpdateInfo info, {
    required void Function(String stage, double progress) onProgress,
    required String notifTitle,
    required String readyTitle,
    required String readyBody,
  }) async {
    try {
      final cachePath =
          await _nativeChannel.invokeMethod<String>('getUpdateCacheDir');
      final baseDir = (cachePath != null && cachePath.isNotEmpty)
          ? cachePath
          : Directory.systemTemp.path;
      final apkFile = File(
        p.join(baseDir, 'axis_update_${info.latestVersion}.apk'),
      );
      final downloaded = await _downloadToFile(
        info,
        apkFile,
        onProgress,
        androidNotifTitle: notifTitle,
      );
      if (!downloaded) {
        try {
          await _nativeChannel.invokeMethod('cancelUpdateNotification');
        } catch (_) {}
        return UpdateApplyStatus.failed;
      }

      onProgress('installing', 0.95);
      final status = await _nativeChannel.invokeMethod<String>('installApk', {
        'path': apkFile.path,
      });
      if (status == 'started') return UpdateApplyStatus.started;
      if (status == 'permission_required') {
        try {
          await _nativeChannel.invokeMethod('showUpdateReady', {
            'title': readyTitle,
            'text': readyBody,
            'path': apkFile.path,
          });
        } catch (_) {}
        return UpdateApplyStatus.permissionRequired;
      }
      try {
        await _nativeChannel.invokeMethod('cancelUpdateNotification');
      } catch (_) {}
      return UpdateApplyStatus.failed;
    } catch (e) {
      debugPrint('Android update error: $e');
      try {
        await _nativeChannel.invokeMethod('cancelUpdateNotification');
      } catch (_) {}
      return UpdateApplyStatus.failed;
    }
  }

  static bool _isDirectoryWritable(String dirPath) {
    try {
      final probe = File(
        p.join(dirPath, '.axis_write_probe_${DateTime.now().microsecondsSinceEpoch}'),
      );
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Pointer<Uint16> _allocWide(
    int heap,
    _HeapAllocDart heapAlloc,
    String text,
  ) {
    const heapZeroMemory = 0x00000008;
    final units = text.codeUnits;
    final ptr = heapAlloc(heap, heapZeroMemory, (units.length + 1) * 2).cast<Uint16>();
    for (var i = 0; i < units.length; i++) {
      ptr[i] = units[i];
    }
    ptr[units.length] = 0;
    return ptr;
  }

  /// Launches an executable via ShellExecuteW so it breaks out of any IDE/debugger
  /// Job Object and survives after `axis.exe` exits.
  static bool _launchDetachedViaShell(
    String file,
    String parameters, {
    bool elevate = false,
  }) {
    if (!Platform.isWindows) return false;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final shell32 = DynamicLibrary.open('shell32.dll');
    final getProcessHeap = kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>('GetProcessHeap');
    final heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
    final heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');
    final shellExecuteW = shell32.lookupFunction<_ShellExecuteWNative, _ShellExecuteWDart>('ShellExecuteW');

    final heap = getProcessHeap();
    final opPtr = _allocWide(heap, heapAlloc, elevate ? 'runas' : 'open');
    final filePtr = _allocWide(heap, heapAlloc, file);
    final paramsPtr = _allocWide(heap, heapAlloc, parameters);

    try {
      const swHide = 0;
      final hInst = shellExecuteW(nullptr, opPtr, filePtr, paramsPtr, nullptr, swHide);
      return hInst > 32;
    } finally {
      heapFree(heap, 0, opPtr.cast<Uint8>());
      heapFree(heap, 0, filePtr.cast<Uint8>());
      heapFree(heap, 0, paramsPtr.cast<Uint8>());
    }
  }
}
