class RoutingRule {
  final String type;
  final String value;
  final String target;
  final bool noResolve;
  final String rawLine;

  const RoutingRule({
    required this.type,
    required this.value,
    required this.target,
    this.noResolve = false,
    this.rawLine = '',
  });

  static RoutingRule? parseLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) return null;

    final parts = trimmed.split(',').map((e) => e.trim()).toList();
    if (parts.length < 2) return null;

    final type = parts[0].toUpperCase();
    if (type == 'MATCH') {
      if (parts.length != 2 || parts[1].isEmpty) return null;
      return RoutingRule(
        type: type,
        value: '',
        target: parts[1],
        rawLine: trimmed,
      );
    }

    if (parts.length < 3 || parts[1].isEmpty || parts[2].isEmpty) return null;
    final hasNoResolve = parts.length >= 4 &&
        parts.skip(3).any((p) => p.toLowerCase() == 'no-resolve');

    return RoutingRule(
      type: type,
      value: parts[1],
      target: parts[2],
      noResolve: hasNoResolve,
      rawLine: trimmed,
    );
  }

  String format() {
    if (type.toUpperCase() == 'MATCH') {
      return 'MATCH,$target';
    }
    final base = '${type.toUpperCase()},$value,$target';
    return noResolve ? '$base,no-resolve' : base;
  }

  String normalizedKey() {
    final t = type.toUpperCase();
    if (t == 'MATCH') {
      return 'MATCH,${target.toUpperCase()}';
    }
    final suffix = noResolve ? ',no-resolve' : '';
    return '$t,${value.toLowerCase()},${target.toUpperCase()}$suffix';
  }
}

class RoutingRuleIssue {
  final int lineNumber;
  final String line;
  final String reason;

  const RoutingRuleIssue({
    required this.lineNumber,
    required this.line,
    required this.reason,
  });
}

class RoutingRuleValidationResult {
  final List<RoutingRule> validRules;
  final int commentLines;
  final List<RoutingRuleIssue> issues;

  const RoutingRuleValidationResult({
    required this.validRules,
    required this.commentLines,
    required this.issues,
  });

  bool get isValid => issues.isEmpty;
}

class RoutingRulePreset {
  final String id;
  final List<String> rules;

  const RoutingRulePreset({
    required this.id,
    required this.rules,
  });
}

class RuleMatchResult {
  final RoutingRule rule;
  final String target;
  final int lineNumber;

  const RuleMatchResult({
    required this.rule,
    required this.target,
    required this.lineNumber,
  });
}

class RoutingRulesService {
  RoutingRulesService._();

  static const List<String> supportedTypes = [
    'DOMAIN-SUFFIX',
    'DOMAIN',
    'DOMAIN-KEYWORD',
    'IP-CIDR',
    'IP-CIDR6',
    'GEOIP',
    'GEOSITE',
    'PROCESS-NAME',
    'DST-PORT',
    'SRC-IP-CIDR',
    'MATCH',
  ];

  static const List<String> defaultTargets = [
    'DIRECT',
    'PROXY',
    'REJECT',
  ];

  static const List<RoutingRulePreset> presets = [
    RoutingRulePreset(
      id: 'lan_bypass',
      rules: [
        'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
        'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
        'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
        'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
        'DOMAIN-SUFFIX,local,DIRECT',
        'DOMAIN-SUFFIX,lan,DIRECT',
      ],
    ),
    RoutingRulePreset(
      id: 'ad_block',
      rules: [
        'GEOSITE,category-ads-all,REJECT',
        'DOMAIN-SUFFIX,doubleclick.net,REJECT',
        'DOMAIN-SUFFIX,googlesyndication.com,REJECT',
        'DOMAIN-SUFFIX,googleadservices.com,REJECT',
      ],
    ),
    RoutingRulePreset(
      id: 'bypass_ru',
      rules: [
        'DOMAIN-SUFFIX,ru,DIRECT',
        'DOMAIN-SUFFIX,su,DIRECT',
        'DOMAIN-SUFFIX,xn--p1ai,DIRECT',
        'GEOIP,RU,DIRECT,no-resolve',
      ],
    ),
    RoutingRulePreset(
      id: 'bypass_cn',
      rules: [
        'GEOSITE,cn,DIRECT',
        'GEOIP,CN,DIRECT,no-resolve',
      ],
    ),
    RoutingRulePreset(
      id: 'proxy_ai',
      rules: [
        'DOMAIN-SUFFIX,openai.com,PROXY',
        'DOMAIN-SUFFIX,chatgpt.com,PROXY',
        'DOMAIN-SUFFIX,anthropic.com,PROXY',
        'DOMAIN-SUFFIX,claude.ai,PROXY',
        'DOMAIN-SUFFIX,gemini.google.com,PROXY',
        'DOMAIN-SUFFIX,perplexity.ai,PROXY',
      ],
    ),
  ];

  static final Set<String> _supportedTypeSet = supportedTypes.toSet();

  static bool isValidIpv4(String input) {
    final parts = input.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      if (part.isEmpty || part.length > 3) return false;
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return false;
      if (part.length > 1 && part.startsWith('0')) return false;
    }
    return true;
  }

  static int? _ipv4ToInt(String input) {
    if (!isValidIpv4(input)) return null;
    final parts = input.split('.').map(int.parse).toList();
    return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3];
  }

  static bool isValidIpv4Cidr(String cidr) {
    final slashParts = cidr.split('/');
    if (slashParts.length != 2) return false;
    if (!isValidIpv4(slashParts[0])) return false;
    final prefix = int.tryParse(slashParts[1]);
    return prefix != null && prefix >= 0 && prefix <= 32;
  }

  static bool matchesIpv4Cidr(String ip, String cidr) {
    final ipVal = _ipv4ToInt(ip);
    if (ipVal == null) return false;
    final slashParts = cidr.split('/');
    if (slashParts.length != 2) return false;
    final networkVal = _ipv4ToInt(slashParts[0]);
    final prefix = int.tryParse(slashParts[1]);
    if (networkVal == null || prefix == null || prefix < 0 || prefix > 32) {
      return false;
    }
    if (prefix == 0) return true;
    final mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    return (ipVal & mask) == (networkVal & mask);
  }

  static RoutingRuleValidationResult validate(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    final validRules = <RoutingRule>[];
    final issues = <RoutingRuleIssue>[];
    int commentLines = 0;

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#')) {
        commentLines++;
        continue;
      }

      final parts = trimmed.split(',').map((e) => e.trim()).toList();
      final type = parts[0].toUpperCase();
      if (!_supportedTypeSet.contains(type)) {
        issues.add(RoutingRuleIssue(
          lineNumber: i + 1,
          line: trimmed,
          reason: 'Unknown rule type: $type',
        ));
        continue;
      }

      final parsed = RoutingRule.parseLine(trimmed);
      if (parsed == null) {
        issues.add(RoutingRuleIssue(
          lineNumber: i + 1,
          line: trimmed,
          reason: type == 'MATCH'
              ? 'MATCH requires format: MATCH,TARGET'
              : 'Requires format: TYPE,VALUE,TARGET',
        ));
        continue;
      }

      if ((type == 'IP-CIDR' || type == 'SRC-IP-CIDR') &&
          !isValidIpv4Cidr(parsed.value)) {
        issues.add(RoutingRuleIssue(
          lineNumber: i + 1,
          line: trimmed,
          reason: 'Invalid IPv4 CIDR: ${parsed.value}',
        ));
        continue;
      }

      validRules.add(parsed);
    }

    return RoutingRuleValidationResult(
      validRules: validRules,
      commentLines: commentLines,
      issues: issues,
    );
  }

  static Set<String> _existingNormalizedRules(String rulesText) {
    final keys = <String>{};
    for (final line in rulesText.split(RegExp(r'\r?\n'))) {
      final rule = RoutingRule.parseLine(line);
      if (rule != null) keys.add(rule.normalizedKey());
    }
    return keys;
  }

  static bool isPresetApplied(String rulesText, RoutingRulePreset preset) {
    final existing = _existingNormalizedRules(rulesText);
    for (final raw in preset.rules) {
      final parsed = RoutingRule.parseLine(raw);
      if (parsed == null || !existing.contains(parsed.normalizedKey())) {
        return false;
      }
    }
    return true;
  }

  static String applyPreset(String rulesText, RoutingRulePreset preset) {
    final existing = _existingNormalizedRules(rulesText);
    final missing = <String>[];
    for (final raw in preset.rules) {
      final parsed = RoutingRule.parseLine(raw);
      if (parsed != null && !existing.contains(parsed.normalizedKey())) {
        missing.add(parsed.format());
      }
    }
    if (missing.isEmpty) return rulesText;

    final trimmed = rulesText.trimRight();
    final block = '# Preset: ${preset.id}\n${missing.join('\n')}';
    return trimmed.isEmpty ? block : '$trimmed\n\n$block';
  }

  static RuleMatchResult? testInput(String rulesText, String input) {
    final query = input.trim();
    if (query.isEmpty) return null;

    final isIp = isValidIpv4(query);
    final lowerQuery = query.toLowerCase();
    final lines = rulesText.split(RegExp(r'\r?\n'));

    for (var i = 0; i < lines.length; i++) {
      final rule = RoutingRule.parseLine(lines[i]);
      if (rule == null) continue;
      final ruleValLower = rule.value.toLowerCase();

      final matched = switch (rule.type) {
        'DOMAIN' => !isIp && lowerQuery == ruleValLower,
        'DOMAIN-SUFFIX' => !isIp &&
            (lowerQuery == ruleValLower ||
                lowerQuery.endsWith('.$ruleValLower')),
        'DOMAIN-KEYWORD' => !isIp && lowerQuery.contains(ruleValLower),
        'IP-CIDR' => isIp && matchesIpv4Cidr(query, rule.value),
        'MATCH' => true,
        _ => false,
      };

      if (matched) {
        return RuleMatchResult(
          rule: rule,
          target: rule.target,
          lineNumber: i + 1,
        );
      }
    }
    return null;
  }
}
