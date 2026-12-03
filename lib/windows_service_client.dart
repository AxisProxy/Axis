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

  /// Устанавливает и запускает `AxisService` (однократный UAC-запрос).
  static Future<bool> installAndStartService() async {
    if (!Platform.isWindows) return false;
    final serviceExe = resolveServiceBinaryPath();
    if (serviceExe == null) {
      debugPrint('axis_service.exe not found next to axis.exe');
      return false;
    }

    try {
      final targetFile = await AppPaths.file('axis_service.exe');
      final escapedSrc = serviceExe.replaceAll("'", "''");
      final escapedDst = targetFile.path.replaceAll("'", "''");
      final script = '''
\$src = '$escapedSrc'
\$bin = '$escapedDst'
sc.exe stop $serviceName | Out-Null
Start-Sleep -Milliseconds 400
sc.exe delete $serviceName | Out-Null
Start-Sleep -Milliseconds 300
Copy-Item -Path \$src -Destination \$bin -Force
sc.exe create $serviceName binPath= "`"\$bin`"" start= auto DisplayName= "Axis Core Service" | Out-Null
sc.exe description $serviceName "Manages Mihomo core for Axis TUN mode without UAC prompts." | Out-Null
sc.exe start $serviceName | Out-Null
''';
      // Используем EncodedCommand с UTF-16LE, как требует powershell.exe
      final utf16Bytes = <int>[];
      for (final unit in script.codeUnits) {
        utf16Bytes.add(unit & 0xFF);
        utf16Bytes.add((unit >> 8) & 0xFF);
      }
      final psEncoded = base64Encode(utf16Bytes);

      final result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Start-Process powershell -ArgumentList "-NoProfile","-EncodedCommand","$psEncoded" -Verb RunAs -Wait -WindowStyle Hidden',
      ]);
      if (result.exitCode != 0) {
        debugPrint('Service install UAC/PowerShell failed: ${result.stderr}');
        return false;
      }

      for (var i = 0; i < 15; i++) {
        if (await isAvailable()) return true;
        await Future.delayed(const Duration(milliseconds: 200));
      }
      return false;
    } catch (e) {
      debugPrint('installAndStartService error: $e');
      return false;
    }
  }
}
