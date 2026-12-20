import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/port_conflict_detector.dart';

void main() {
  test('detects busy port and suggests next available port', () async {
    final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => occupied.close());

    expect(
      await PortConflictDetector.isPortAvailable(occupied.port),
      isFalse,
    );
    final suggested = await PortConflictDetector.findAvailablePort(
      preferredPort: occupied.port,
      maxOffset: 10,
    );
    expect(suggested, isNotNull);
    expect(suggested, isNot(occupied.port));
  });

  test('rejects invalid port numbers', () async {
    expect(await PortConflictDetector.isPortAvailable(0), isFalse);
    expect(await PortConflictDetector.isPortAvailable(70000), isFalse);
  });
}
