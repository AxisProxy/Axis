import 'routing_rules_service.dart';

enum RuleConflictKind { duplicate, shadowedByMatch }

class RuleConflict {
  final int lineNumber;
  final String line;
  final RuleConflictKind kind;

  const RuleConflict({
    required this.lineNumber,
    required this.line,
    required this.kind,
  });
}

class RuleConflictService {
  RuleConflictService._();

  static List<RuleConflict> analyze(String rulesText) {
    final lines = rulesText.split(RegExp(r'\r?\n'));
    final seen = <String>{};
    final conflicts = <RuleConflict>[];
    var sawMatch = false;

    for (var i = 0; i < lines.length; i++) {
      final parsed = RoutingRule.parseLine(lines[i]);
      if (parsed == null) continue;

      if (sawMatch) {
        conflicts.add(
          RuleConflict(
            lineNumber: i + 1,
            line: parsed.rawLine,
            kind: RuleConflictKind.shadowedByMatch,
          ),
        );
        continue;
      }

      final key = parsed.normalizedKey();
      if (!seen.add(key)) {
        conflicts.add(
          RuleConflict(
            lineNumber: i + 1,
            line: parsed.rawLine,
            kind: RuleConflictKind.duplicate,
          ),
        );
      }

      if (parsed.type == 'MATCH') {
        sawMatch = true;
      }
    }

    return conflicts;
  }
}
