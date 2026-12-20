import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:axis/core_service.dart';
import 'package:axis/services/server_export_service.dart';

void main() {
  const entries = [
    ServerEntry(
      name: 'NL',
      link: 'vless://a@nl.example.com:443#NL',
      isCustom: true,
      source: 'custom',
    ),
    ServerEntry(
      name: 'NL Dup',
      link: 'vless://a@nl.example.com:443#NL',
      isCustom: true,
      source: 'custom',
    ),
    ServerEntry(
      name: 'YAML only',
      link: '',
      isCustom: false,
      source: 'subscription',
    ),
    ServerEntry(
      name: 'DE',
      link: 'trojan://p@de.example.com:443#DE',
      isCustom: true,
      source: 'custom',
    ),
  ];

  test('filters valid unique server links', () {
    final out = ServerExportService.filterExportableServers(entries);
    expect(out.length, 2);
    expect(out.map((e) => e.name).toList(), ['NL', 'DE']);
  });

  test('formats plain multiline links and base64 bundle cleanly', () {
    final plain = ServerExportService.formatLinksAsText(entries);
    expect(
      plain,
      'vless://a@nl.example.com:443#NL\ntrojan://p@de.example.com:443#DE',
    );

    final b64 = ServerExportService.encodeLinksAsBase64Bundle(entries);
    expect(utf8.decode(base64.decode(b64)), plain);
    expect(ServerExportService.encodeLinksAsBase64Bundle(const []), isEmpty);
  });
}
