import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'app_paths.dart';

typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

typedef _HeapAllocNative = Pointer<Uint8> Function(IntPtr hHeap, Uint32 dwFlags, IntPtr dwBytes);
typedef _HeapAllocDart = Pointer<Uint8> Function(int hHeap, int dwFlags, int dwBytes);

typedef _HeapFreeNative = Int32 Function(IntPtr hHeap, Uint32 dwFlags, Pointer<Uint8> lpMem);
typedef _HeapFreeDart = int Function(int hHeap, int dwFlags, Pointer<Uint8> lpMem);

typedef _CallNamedPipeWNative = Int32 Function(
  Pointer<Uint16> lpNamedPipeName,
  Pointer<Uint8> lpInBuffer,
  Uint32 nInBufferSize,
  Pointer<Uint8> lpOutBuffer,
  Uint32 nOutBufferSize,
  Pointer<Uint32> lpBytesRead,
  Uint32 nTimeOut,
);
typedef _CallNamedPipeWDart = int Function(
  Pointer<Uint16> lpNamedPipeName,
  Pointer<Uint8> lpInBuffer,
  int nInBufferSize,
  Pointer<Uint8> lpOutBuffer,
  int nOutBufferSize,
  Pointer<Uint32> lpBytesRead,
  int nTimeOut,
);

typedef _WaitForSingleObjectNative = Uint32 Function(Pointer<Void> hHandle, Uint32 dwMilliseconds);
typedef _WaitForSingleObjectDart = int Function(Pointer<Void> hHandle, int dwMilliseconds);

typedef _GetExitCodeProcessNative = Int32 Function(Pointer<Void> hProcess, Pointer<Uint32> lpExitCode);
typedef _GetExitCodeProcessDart = int Function(Pointer<Void> hProcess, Pointer<Uint32> lpExitCode);

typedef _CloseHandleNative = Int32 Function(Pointer<Void> hObject);
typedef _CloseHandleDart = int Function(Pointer<Void> hObject);

final class _ShellExecuteInfoW extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int fMask;
  external Pointer<Void> hwnd;
  external Pointer<Uint16> lpVerb;
  external Pointer<Uint16> lpFile;
  external Pointer<Uint16> lpParameters;
  external Pointer<Uint16> lpDirectory;
  @Int32()
  external int nShow;
  external Pointer<Void> hInstApp;
  external Pointer<Void> lpIDList;
  external Pointer<Uint16> lpClass;
  external Pointer<Void> hkeyClass;
  @Uint32()
  external int dwHotKey;
  external Pointer<Void> hMonitor;
  external Pointer<Void> hProcess;
}

typedef _ShellExecuteExWNative = Int32 Function(Pointer<_ShellExecuteInfoW> pExecInfo);
typedef _ShellExecuteExWDart = int Function(Pointer<_ShellExecuteInfoW> pExecInfo);

/// Клиент для взаимодействия с Windows-службой `AxisService` через Named Pipe.
class WindowsServiceClient {
  static const String serviceName = 'AxisService';
  static const String pipeName = r'\\.\pipe\axis_service';

  static String? _callPipeSync(String command, int timeoutMs) {
    if (!Platform.isWindows) return null;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final getProcessHeap = kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>('GetProcessHeap');
    final heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
    final heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');
    final callNamedPipeW = kernel32.lookupFunction<_CallNamedPipeWNative, _CallNamedPipeWDart>('CallNamedPipeW');

    final heap = getProcessHeap();
    const heapZeroMemory = 0x00000008;

    final pipeUnits = pipeName.codeUnits;
    final pipePtr = heapAlloc(heap, heapZeroMemory, (pipeUnits.length + 1) * 2).cast<Uint16>();

    final inBytes = utf8.encode('$command\n');
    final inPtr = heapAlloc(heap, heapZeroMemory, inBytes.length + 1);

    const outBufSize = 4096;
    final outPtr = heapAlloc(heap, heapZeroMemory, outBufSize);
    final bytesReadPtr = heapAlloc(heap, heapZeroMemory, 4).cast<Uint32>();

    try {
      for (var i = 0; i < pipeUnits.length; i++) {
        pipePtr[i] = pipeUnits[i];
      }
      pipePtr[pipeUnits.length] = 0;

      for (var i = 0; i < inBytes.length; i++) {
        inPtr[i] = inBytes[i];
      }

      final ok = callNamedPipeW(
        pipePtr,
        inPtr,
        inBytes.length,
        outPtr,
        outBufSize - 1,
        bytesReadPtr,
        timeoutMs,
      );
      if (ok == 0) return null;

      final readCount = bytesReadPtr.value;
      if (readCount <= 0) return '';
      final list = outPtr.asTypedList(readCount);
      return utf8.decode(list, allowMalformed: true).trim();
    } finally {
      heapFree(heap, 0, pipePtr.cast<Uint8>());
      heapFree(heap, 0, inPtr);
      heapFree(heap, 0, outPtr);
      heapFree(heap, 0, bytesReadPtr.cast<Uint8>());
    }
  }

  static Future<String?> sendCommand(String command, {int timeoutMs = 3000}) async {
    if (!Platform.isWindows) return null;
    try {
      return await Isolate.run(() => _callPipeSync(command, timeoutMs));
    } catch (e) {
      debugPrint('Service pipe error: $e');
      return null;
    }
  }

  static Future<bool> isAvailable() async {
    final resp = await sendCommand('PING', timeoutMs: 1000);
    return resp == 'OK';
  }

  static Future<bool> startMihomo({
    required String exePath,
    required String dataDir,
    required String configPath,
  }) async {
    final resp = await sendCommand('START|$exePath|$dataDir|$configPath', timeoutMs: 5000);
    return resp != null && resp.startsWith('OK|');
  }

  static Future<bool> stopMihomo() async {
    final resp = await sendCommand('STOP', timeoutMs: 4000);
    return resp == 'OK';
  }

  static String? resolveServiceBinaryPath() {
    if (!Platform.isWindows) return null;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidate = p.join(exeDir, 'axis_service.exe');
    if (File(candidate).existsSync()) return candidate;
    return null;
  }

  static Future<bool> isServiceInstalled() async {
    if (!Platform.isWindows) return false;
    try {
      final res = await Process.run('sc.exe', ['query', serviceName]);
      return res.exitCode == 0;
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

  static bool _runElevatedSelfSync(String exePath, String arguments) {
    if (!Platform.isWindows) return false;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final shell32 = DynamicLibrary.open('shell32.dll');

    final getProcessHeap = kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>('GetProcessHeap');
    final heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
    final heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');
    final waitForSingleObject = kernel32.lookupFunction<_WaitForSingleObjectNative, _WaitForSingleObjectDart>('WaitForSingleObject');
    final getExitCodeProcess = kernel32.lookupFunction<_GetExitCodeProcessNative, _GetExitCodeProcessDart>('GetExitCodeProcess');
    final closeHandle = kernel32.lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
    final shellExecuteExW = shell32.lookupFunction<_ShellExecuteExWNative, _ShellExecuteExWDart>('ShellExecuteExW');

    final heap = getProcessHeap();
    const heapZeroMemory = 0x00000008;
    const seeMaskNoCloseProcess = 0x00000040;
    const swHide = 0;

    final seiPtr = heapAlloc(heap, heapZeroMemory, sizeOf<_ShellExecuteInfoW>()).cast<_ShellExecuteInfoW>();
    final verbPtr = _allocWide(heap, heapAlloc, 'runas');
    final filePtr = _allocWide(heap, heapAlloc, exePath);
    final paramsPtr = _allocWide(heap, heapAlloc, arguments);
    final exitCodePtr = heapAlloc(heap, heapZeroMemory, 4).cast<Uint32>();

    try {
      seiPtr.ref
        ..cbSize = sizeOf<_ShellExecuteInfoW>()
        ..fMask = seeMaskNoCloseProcess
        ..hwnd = nullptr
        ..lpVerb = verbPtr
        ..lpFile = filePtr
        ..lpParameters = paramsPtr
        ..lpDirectory = nullptr
        ..nShow = swHide;

      final ok = shellExecuteExW(seiPtr);
      if (ok == 0) return false;

      final hProcess = seiPtr.ref.hProcess;
      if (hProcess == nullptr) return false;
      try {
        waitForSingleObject(hProcess, 60000);
        if (getExitCodeProcess(hProcess, exitCodePtr) == 0) return false;
        return exitCodePtr.value == 0;
      } finally {
        closeHandle(hProcess);
      }
    } finally {
      heapFree(heap, 0, seiPtr.cast<Uint8>());
      heapFree(heap, 0, verbPtr.cast<Uint8>());
      heapFree(heap, 0, filePtr.cast<Uint8>());
      heapFree(heap, 0, paramsPtr.cast<Uint8>());
      heapFree(heap, 0, exitCodePtr.cast<Uint8>());
    }
  }

  static Future<bool> _runElevatedSelf(String arguments) async {
    if (!Platform.isWindows) return false;
    final exePath = Platform.resolvedExecutable;
    try {
      return await Isolate.run(() => _runElevatedSelfSync(exePath, arguments));
    } catch (e) {
      debugPrint('Elevated helper error: $e');
      return false;
    }
  }

  /// Устанавливает и запускает `AxisService` (однократный UAC-запрос от имени Axis).
  static Future<bool> installAndStartService({
    void Function(String step, double progress)? onProgress,
  }) async {
    if (!Platform.isWindows) return false;
    onProgress?.call('checking_binary', 0.15);
    final serviceExe = resolveServiceBinaryPath();
    if (serviceExe == null) {
      debugPrint('axis_service.exe not found next to axis.exe');
      return false;
    }

    try {
      onProgress?.call('requesting_uac', 0.35);
      final targetFile = await AppPaths.file('axis_service.exe');
      final ok = await _runElevatedSelf(
        '--install-service "$serviceExe" "${targetFile.path}"',
      );
      if (!ok) {
        debugPrint('Service install UAC/helper failed');
        return false;
      }

      onProgress?.call('starting_service', 0.70);
      for (var i = 0; i < 15; i++) {
        if (await isAvailable()) {
          onProgress?.call('ready', 1.0);
          return true;
        }
        final stepProgress = 0.70 + (i / 15) * 0.28;
        onProgress?.call('starting_service', stepProgress);
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return false;
    } catch (e) {
      debugPrint('installAndStartService error: $e');
      return false;
    }
  }

  /// Останавливает и удаляет службу `AxisService` из Windows (UAC-запрос от имени Axis).
  static Future<bool> uninstallService() async {
    if (!Platform.isWindows) return false;
    try {
      await stopMihomo();
      final targetFile = await AppPaths.file('axis_service.exe');
      final ok = await _runElevatedSelf(
        '--uninstall-service "${targetFile.path}"',
      );
      if (!ok) return false;
      for (var i = 0; i < 10; i++) {
        if (!(await isServiceInstalled())) return true;
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return !(await isServiceInstalled());
    } catch (e) {
      debugPrint('uninstallService error: $e');
      return false;
    }
  }
}
