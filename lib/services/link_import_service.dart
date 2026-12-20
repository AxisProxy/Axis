import 'dart:convert';
import 'server_selection_service.dart';

class ImportedServerLink {
  final String name;
  final String link;
  final String protocol;

  const ImportedServerLink({
    required this.name,
    required this.link,
    required this.protocol,
  });
}

class ScriptSnippet {
  final String id;
  final String code;

  const ScriptSnippet({
    required this.id,
    required this.code,
  });
}

class LinkImportService {
  LinkImportService._();

  static final RegExp _schemeRegex = RegExp(
    r'^(vless|vmess|trojan|ss|hysteria2|hy2|tuic|socks|socks5)://',
    caseSensitive: false,
  );

  static const List<ScriptSnippet> scriptSnippets = [
    ScriptSnippet(
      id: 'doh_dns',
      code: '''// Force Cloudflare DoH DNS
function main(config, profileName) {
  if (!config) return config;
  config.dns = Object.assign({}, config.dns, {
    enable: true,
    'enhanced-mode': 'fake-ip',
    nameserver: [
      'https://1.1.1.1/dns-query',
      'https://1.0.0.1/dns-query',
    ],
  });
  return config;
}
''',
    ),
    ScriptSnippet(
      id: 'prepend_rules',
      code: '''// Prepend custom DIRECT / REJECT rules
function main(config, profileName) {
  if (!config) return config;
  const extra = [
    'DOMAIN-SUFFIX,local,DIRECT',
    'DOMAIN-SUFFIX,doubleclick.net,REJECT',
  ];
  config.rules = extra.concat(Array.isArray(config.rules) ? config.rules : []);
  return config;
}
''',
    ),
    ScriptSnippet(
      id: 'filter_info_nodes',
      code: '''// Remove traffic/expiry info nodes from proxy groups
function main(config, profileName) {
  if (!config || !Array.isArray(config['proxy-groups'])) return config;
  const infoPattern = /remain|expire|traffic|website|telegram|осталось|истекает|трафик/i;
  config['proxy-groups'] = config['proxy-groups'].map((group) => {
    if (!Array.isArray(group.proxies)) return group;
    const filtered = group.proxies.filter((name) => !infoPattern.test(String(name)));
    return Object.assign({}, group, {
      proxies: filtered.length > 0 ? filtered : group.proxies,
    });
  });
  return config;
}
''',
    ),
    ScriptSnippet(
      id: 'url_test_group',
      code: '''// Add an automatic fastest URL-test group
function main(config, profileName) {
  if (!config || !Array.isArray(config.proxies)) return config;
  const names = config.proxies.map((p) => p.name).filter(Boolean);
  if (names.length === 0) return config;
  const autoGroup = {
    name: 'AUTO-FASTEST',
    type: 'url-test',
    url: 'http://www.gstatic.com/generate_204',
    interval: 300,
    tolerance: 50,
    proxies: names,
  };
  const groups = Array.isArray(config['proxy-groups']) ? config['proxy-groups'] : [];
  if (!groups.some((g) => g.name === autoGroup.name)) {
    config['proxy-groups'] = [autoGroup].concat(groups);
  }
  return config;
}
''',
    ),
  ];

  static String _tryDecodeBase64Bundle(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < 16 || compact.contains('://')) return raw;
    try {
      final normalized = base64.normalize(
        compact.replaceAll('-', '+').replaceAll('_', '/'),
      );
      final decoded = utf8.decode(base64.decode(normalized), allowMalformed: true);
      if (decoded.contains('://')) {
        return decoded;
      }
    } catch (_) {}
    return raw;
  }

  static String _extractName(String link, int fallbackIndex) {
    final lower = link.toLowerCase();
    if (lower.startsWith('vmess://')) {
      try {
        final rawB64 = link.substring('vmess://'.length).trim();
        final normalized = base64.normalize(
          rawB64.replaceAll('-', '+').replaceAll('_', '/'),
        );
        final decoded = utf8.decode(base64.decode(normalized));
        final json = jsonDecode(decoded);
        if (json is Map) {
          final ps = (json['ps'] ?? '').toString().trim();
          if (ps.isNotEmpty) return ps;
          final add = (json['add'] ?? '').toString().trim();
          final port = (json['port'] ?? '').toString().trim();
          if (add.isNotEmpty) {
            return port.isNotEmpty ? '$add:$port' : add;
          }
        }
      } catch (_) {}
    }

    final hashIdx = link.indexOf('#');
    if (hashIdx >= 0 && hashIdx < link.length - 1) {
      final frag = link.substring(hashIdx + 1).trim();
      if (frag.isNotEmpty) {
        try {
          return Uri.decodeComponent(frag);
        } catch (_) {
          return frag;
        }
      }
    }

    try {
      final uri = Uri.parse(link);
      if (uri.host.isNotEmpty) {
        return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      }
    } catch (_) {}

    return 'Server $fallbackIndex';
  }

  static List<ImportedServerLink> extractServerLinks(String rawInput) {
    final expanded = _tryDecodeBase64Bundle(rawInput.trim());
    final seen = <String>{};
    final out = <ImportedServerLink>[];

    for (final line in expanded.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!_schemeRegex.hasMatch(trimmed)) continue;
      if (!seen.add(trimmed)) continue;

      final badge = ServerSelectionService.extractProtocolBadge(trimmed);
      final name = _extractName(trimmed, out.length + 1);
      out.add(
        ImportedServerLink(
          name: name,
          link: trimmed,
          protocol: badge.isNotEmpty ? badge : 'PROXY',
        ),
      );
    }

    return out;
  }
}
