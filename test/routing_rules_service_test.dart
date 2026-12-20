import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/routing_rules_service.dart';

void main() {
  group('RoutingRule.parseLine & format', () {
    test('parses standard rule with optional no-resolve', () {
      final r = RoutingRule.parseLine('DOMAIN-SUFFIX,google.com,PROXY');
      expect(r, isNotNull);
      expect(r!.type, 'DOMAIN-SUFFIX');
      expect(r.value, 'google.com');
      expect(r.target, 'PROXY');
      expect(r.noResolve, isFalse);
      expect(r.format(), 'DOMAIN-SUFFIX,google.com,PROXY');

      final cidr = RoutingRule.parseLine('ip-cidr,192.168.0.0/16,DIRECT,no-resolve');
      expect(cidr, isNotNull);
      expect(cidr!.type, 'IP-CIDR');
      expect(cidr.noResolve, isTrue);
      expect(cidr.format(), 'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve');
    });

    test('parses MATCH rule and ignores comments/empty lines', () {
      expect(RoutingRule.parseLine('   '), isNull);
      expect(RoutingRule.parseLine('# comment'), isNull);

      final m = RoutingRule.parseLine('match,DIRECT');
      expect(m, isNotNull);
      expect(m!.type, 'MATCH');
      expect(m.value, isEmpty);
      expect(m.target, 'DIRECT');
      expect(m.format(), 'MATCH,DIRECT');
    });
  });

  group('RoutingRulesService.validate', () {
    test('validates clean ruleset with comments', () {
      const text = '''
# LAN bypass
IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
DOMAIN-SUFFIX,example.com,PROXY
MATCH,PROXY
''';
      final result = RoutingRulesService.validate(text);
      expect(result.isValid, isTrue);
      expect(result.commentLines, 1);
      expect(result.validRules.length, 3);
      expect(result.issues, isEmpty);
    });

    test('flags unknown rule types, missing args, and invalid IPv4 CIDR', () {
      const text = '''
BOGUS,example.com,DIRECT
DOMAIN-SUFFIX,onlyone
IP-CIDR,999.0.0.1/24,DIRECT
IP-CIDR,10.0.0.0/33,DIRECT
MATCH,A,B
''';
      final result = RoutingRulesService.validate(text);
      expect(result.isValid, isFalse);
      expect(result.validRules, isEmpty);
      expect(result.issues.length, 5);
      expect(result.issues[0].lineNumber, 1);
      expect(result.issues[2].reason, contains('Invalid IPv4 CIDR'));
      expect(result.issues[3].reason, contains('Invalid IPv4 CIDR'));
    });
  });

  group('RoutingRulesService presets', () {
    test('applies preset and deduplicates repeated applications', () {
      final preset = RoutingRulesService.presets.firstWhere(
        (p) => p.id == 'bypass_cn',
      );
      expect(RoutingRulesService.isPresetApplied('', preset), isFalse);

      final once = RoutingRulesService.applyPreset('', preset);
      expect(RoutingRulesService.isPresetApplied(once, preset), isTrue);
      expect(once, contains('# Preset: bypass_cn'));

      final twice = RoutingRulesService.applyPreset(once, preset);
      expect(twice, equals(once));
    });

    test('skips rules that already exist in user ruleset', () {
      final preset = RoutingRulesService.presets.firstWhere(
        (p) => p.id == 'bypass_cn',
      );
      const initial = 'GEOSITE,cn,DIRECT';
      final applied = RoutingRulesService.applyPreset(initial, preset);
      expect(
        RegExp(r'GEOSITE,cn,DIRECT').allMatches(applied).length,
        1,
      );
      expect(applied, contains('GEOIP,CN,DIRECT,no-resolve'));
      expect(RoutingRulesService.isPresetApplied(applied, preset), isTrue);
    });
  });

  group('RoutingRulesService.testInput', () {
    const rules = '''
DOMAIN,api.openai.com,DIRECT
DOMAIN-SUFFIX,openai.com,PROXY
DOMAIN-KEYWORD,ads,REJECT
IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
MATCH,PROXY
''';

    test('matches exact domain before suffix', () {
      final res = RoutingRulesService.testInput(rules, 'api.openai.com');
      expect(res, isNotNull);
      expect(res!.target, 'DIRECT');
      expect(res.lineNumber, 1);
    });

    test('matches domain suffix for exact and subdomain', () {
      final sub = RoutingRulesService.testInput(rules, 'chat.openai.com');
      expect(sub?.target, 'PROXY');
      expect(sub?.lineNumber, 2);

      final root = RoutingRulesService.testInput(rules, 'openai.com');
      expect(root?.target, 'PROXY');
      expect(root?.lineNumber, 2);

      final fake = RoutingRulesService.testInput(rules, 'notopenai.com');
      expect(fake?.rule.type, 'MATCH');
    });

    test('matches keyword', () {
      final res = RoutingRulesService.testInput(rules, 'my-ads-tracker.net');
      expect(res?.target, 'REJECT');
      expect(res?.lineNumber, 3);
    });

    test('matches IPv4 CIDR and falls back to MATCH otherwise', () {
      final inside = RoutingRulesService.testInput(rules, '192.168.42.5');
      expect(inside?.target, 'DIRECT');
      expect(inside?.lineNumber, 4);

      final outside = RoutingRulesService.testInput(rules, '8.8.8.8');
      expect(outside?.target, 'PROXY');
      expect(outside?.rule.type, 'MATCH');
      expect(outside?.lineNumber, 5);
    });
  });
}
