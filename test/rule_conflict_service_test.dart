import 'package:flutter_test/flutter_test.dart';
import 'package:axis/services/rule_conflict_service.dart';

void main() {
  test('returns empty list for clean ruleset ending with MATCH', () {
    const text = '''
# header
DOMAIN-SUFFIX,google.com,DIRECT
IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
MATCH,PROXY
''';
    expect(RuleConflictService.analyze(text), isEmpty);
  });

  test('detects duplicate rules and rules shadowed by MATCH', () {
    const text = '''
DOMAIN-SUFFIX,google.com,DIRECT
domain-suffix,google.com,direct
MATCH,PROXY
DOMAIN-SUFFIX,openai.com,PROXY
''';
    final conflicts = RuleConflictService.analyze(text);
    expect(conflicts.length, 2);
    expect(conflicts[0].kind, RuleConflictKind.duplicate);
    expect(conflicts[0].lineNumber, 2);
    expect(conflicts[1].kind, RuleConflictKind.shadowedByMatch);
    expect(conflicts[1].lineNumber, 4);
  });
}
