import 'package:yaml/yaml.dart';

class ParsedYamlProfile {
  final String rawYaml;
  final List<Map<String, String>> servers;
  final int groupCount;

  const ParsedYamlProfile({
    required this.rawYaml,
    required this.servers,
    required this.groupCount,
  });
}

class YamlProfileService {
  YamlProfileService._();

  static ParsedYamlProfile? parse(String rawYaml) {
    final trimmed = rawYaml.trim();
    if (trimmed.isEmpty) return null;
    try {
      final doc = loadYaml(trimmed);
      if (doc is! YamlMap) return null;

      final hasProxies = doc['proxies'] is YamlList;
      final hasProviders = doc['proxy-providers'] is YamlMap;
      final hasGroups = doc['proxy-groups'] is YamlList;
      if (!hasProxies && !hasProviders && !hasGroups) return null;

      final servers = <Map<String, String>>[];
      if (hasProxies) {
        for (final item in doc['proxies'] as YamlList) {
          if (item is YamlMap) {
            final name = (item['name'] ?? '').toString().trim();
            if (name.isNotEmpty) {
              servers.add({'name': name, 'link': ''});
            }
          }
        }
      }

      final groupCount = hasGroups ? (doc['proxy-groups'] as YamlList).length : 0;
      if (servers.isEmpty && groupCount == 0 && !hasProviders) return null;

      return ParsedYamlProfile(
        rawYaml: trimmed,
        servers: servers,
        groupCount: groupCount,
      );
    } catch (_) {
      return null;
    }
  }
}
