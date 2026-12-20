import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/yaml_profile_service.dart';

void main() {
  group('YamlProfileService.parse', () {
    test('parses valid Mihomo YAML profile with proxies and groups', () {
      const yaml = '''
proxies:
  - name: "DE-1"
    type: ss
    server: 1.2.3.4
    port: 8388
  - name: "NL-2"
    type: trojan
    server: 5.6.7.8
    port: 443
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
      - DE-1
      - NL-2
''';
      final parsed = YamlProfileService.parse(yaml);
      expect(parsed, isNotNull);
      expect(parsed!.servers.length, 2);
      expect(parsed.servers[0]['name'], 'DE-1');
      expect(parsed.servers[1]['name'], 'NL-2');
      expect(parsed.groupCount, 1);
    });

    test('accepts provider-only YAML profile', () {
      const yaml = '''
proxy-providers:
  main:
    type: http
    url: https://example.com/sub.yaml
''';
      final parsed = YamlProfileService.parse(yaml);
      expect(parsed, isNotNull);
      expect(parsed!.servers, isEmpty);
      expect(parsed.groupCount, 0);
    });

    test('rejects invalid YAML, non-map YAML, and unrelated maps', () {
      expect(YamlProfileService.parse(''), isNull);
      expect(YamlProfileService.parse('just a string'), isNull);
      expect(YamlProfileService.parse('foo: bar\nbaz: 123'), isNull);
      expect(YamlProfileService.parse('proxies: [unclosed'), isNull);
    });
  });
}
