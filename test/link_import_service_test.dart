import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/link_import_service.dart';

void main() {
  group('LinkImportService.extractServerLinks', () {
    test('extracts multiline links, decodes fragments, and deduplicates', () {
      const input = '''
vless://uuid@example.com:443#DE%20Frankfurt
not-a-valid-link
trojan://pass@nl.example.com:443#NL-1
vless://uuid@example.com:443#DE%20Frankfurt
hy2://pass@fi.example.com:8443
''';
      final items = LinkImportService.extractServerLinks(input);
      expect(items.length, 3);
      expect(items[0].name, 'DE Frankfurt');
      expect(items[0].protocol, 'VLESS');
      expect(items[1].name, 'NL-1');
      expect(items[1].protocol, 'Trojan');
      expect(items[2].name, 'fi.example.com:8443');
      expect(items[2].protocol, 'Hy2');
    });

    test('parses VMess base64 JSON ps name', () {
      final vmessJson = jsonEncode({
        'ps': 'Tokyo Fast',
        'add': 'jp.example.com',
        'port': 443,
      });
      final link = 'vmess://${base64.encode(utf8.encode(vmessJson))}';
      final items = LinkImportService.extractServerLinks(link);
      expect(items.length, 1);
      expect(items.first.name, 'Tokyo Fast');
      expect(items.first.protocol, 'VMess');
    });

    test('decodes base64-encoded link bundle', () {
      const plain =
          'ss://method:pass@1.2.3.4:8388#SS1\ntuic://u:p@5.6.7.8:443#TUIC1';
      final encoded = base64.encode(utf8.encode(plain));
      final items = LinkImportService.extractServerLinks(encoded);
      expect(items.length, 2);
      expect(items[0].name, 'SS1');
      expect(items[0].protocol, 'SS');
      expect(items[1].name, 'TUIC1');
      expect(items[1].protocol, 'TUIC');
    });
  });

  group('LinkImportService.scriptSnippets', () {
    test('provides valid unique snippets containing function main', () {
      final ids = LinkImportService.scriptSnippets.map((s) => s.id).toSet();
      expect(ids.length, LinkImportService.scriptSnippets.length);
      for (final snippet in LinkImportService.scriptSnippets) {
        expect(snippet.code, contains('function main('));
      }
    });
  });
}
