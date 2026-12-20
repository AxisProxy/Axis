import 'dart:io';

class PortConflictDetector {
  PortConflictDetector._();

  static Future<bool> isPortAvailable(
    int port, {
    InternetAddress? address,
  }) async {
    if (port < 1 || port > 65535) return false;
    ServerSocket? socket;
    try {
      socket = await ServerSocket.bind(
        address ?? InternetAddress.loopbackIPv4,
        port,
      );
      return true;
    } on SocketException {
      return false;
    } finally {
      await socket?.close();
    }
  }

  static Future<int?> findAvailablePort({
    required int preferredPort,
    int maxOffset = 20,
    InternetAddress? address,
  }) async {
    final host = address ?? InternetAddress.loopbackIPv4;
    for (var offset = 0; offset <= maxOffset; offset++) {
      final candidate = preferredPort + offset;
      if (candidate < 1024 || candidate > 65535) continue;
      if (await isPortAvailable(candidate, address: host)) {
        return candidate;
      }
    }
    return null;
  }
}
