import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:http/http.dart' as http;
import 'package:yaml/yaml.dart';
import 'package:flutter_js/flutter_js.dart';
import 'app_paths.dart';
import 'windows_service_client.dart';

class SubscriptionUpdateResult {
  final bool success;
  final String? subscriptionName;
  final String? subscriptionId;
  final int serverCount;

  const SubscriptionUpdateResult({
    required this.success,
    this.subscriptionName,
    this.subscriptionId,
    this.serverCount = 0,
  });
}

class IpInfo {
  final String ip;
  final String? countryCode;
  const IpInfo(this.ip, this.countryCode);
}

class ServerEntry {
  final String name;
  final String link;
  final bool isCustom;
  final String? countryCode;
  final String source;
  final String? subscriptionId;

  const ServerEntry({
    required this.name,
    required this.link,
    required this.isCustom,
    this.countryCode,
    this.source = 'subscription',
    this.subscriptionId,
  });
}

class SubscriptionGroup {
  final String id;
  final String name;
  final String url;
  final List<ServerEntry> servers;
  final String extensionScript;
  final bool extensionScriptEnabled;

  const SubscriptionGroup({
    required this.id,
    required this.name,
    required this.url,
    required this.servers,
    this.extensionScript = '',
    this.extensionScriptEnabled = true,
  });

  bool get hasActiveScript =>
      extensionScriptEnabled && extensionScript.trim().isNotEmpty;
}

class MihomoSelectorGroup {
  final String name;
  final String type;
  final String? now;
  final List<String> all;
  final bool isSelectable;
  final bool hidden;

  const MihomoSelectorGroup({
    required this.name,
    required this.type,
    required this.now,
    required this.all,
    required this.isSelectable,
    this.hidden = false,
  });
}

class CoreSettings {
  final bool tunEnabled;
  final bool customDnsEnabled;
  final String dnsPrimary;
  final String dnsSecondary;
  final String routingRules;

  const CoreSettings({
    this.tunEnabled = false,
    this.customDnsEnabled = false,
    this.dnsPrimary = '1.1.1.1',
    this.dnsSecondary = '8.8.8.8',
    this.routingRules = '',
  });
}

class CoreService {
  static const String modeTun = 'TUN';
  static const String modeSysProxy = 'Системный прокси';
  static const String modeProxy = 'Просто прокси';
  static const String _controllerBaseUrl = 'http://127.0.0.1:9090';
  static const String _proxyBypassList =
      'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;'
      '172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;'
      '172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;'
      '192.168.*;<local>';

  // Запрашиваем подписку сначала с Clash/Mihomo UA (для YAML с селекторами),
  // а если панель не отдаёт 200 или конфиг — делаем fallback на mihomo и v2rayN.
  static const List<String> _subscriptionUserAgents = [
    'clash-verge/v2.0.0',
    'mihomo/1.19.0',
    'v2rayN/6.45',
  ];

  String currentMode = modeTun;
  List<Map<String, String>> _serversData = [];
  List<Map<String, dynamic>> _subscriptions = [];
  String? _selectedServerName;
  String? _selectedServerLink;
  String? _activeSubscriptionId;
  Map<String, String> _selectorSelections = {};
  Process? _mihomoProcess;
  bool _runningViaService = false;
  StreamSubscription<String>? _mihomoStdoutSub;
  StreamSubscription<String>? _mihomoStderrSub;
  bool _systemProxyEnabled = false;
  CoreSettings settings = const CoreSettings();

  String? get selectedServerName => _selectedServerName;
  String? get activeSubscriptionId => _activeSubscriptionId;
  bool get isRunning => _mihomoProcess != null || _runningViaService;
  Map<String, String> get selectorSelections => Map.unmodifiable(_selectorSelections);

  void applyActiveSubscriptionId(String? id) {
    _activeSubscriptionId = (id == null || id.isEmpty) ? null : id;
  }

  Map<String, dynamic>? _findActiveYamlSubscription() {
    if (_activeSubscriptionId != null) {
      for (final s in _subscriptions) {
        if ((s['id'] ?? '').toString() == _activeSubscriptionId &&
            (s['format'] ?? '') == 'yaml' &&
            (s['rawYaml'] ?? '').toString().trim().isNotEmpty) {
          return s;
        }
      }
    }
    for (final s in _subscriptions) {
      if ((s['format'] ?? '') == 'yaml' && (s['rawYaml'] ?? '').toString().trim().isNotEmpty) {
        return s;
      }
    }
    return null;
  }

  void applySelectorSelections(Map<String, String> selections) {
    _selectorSelections = Map<String, String>.from(selections);
  }

  // Директория данных выбирается централизованно (обычная %LOCALAPPDATA%\Axis
  // или, при запуске с -portable, папка рядом с программой).
  Future<String> get _axisPath async {
    final dir = await AppPaths.dataDir();
    return dir.path;
  }

  Future<File> get _subFile async {
    final path = await _axisPath;
    return File(p.join(path, 'sub_servers.txt'));
  }

  Future<File> get _customServersFile async {
    final path = await _axisPath;
    return File(p.join(path, 'custom_servers.json'));
  }

  Future<File> get _subscriptionsFile async {
    final path = await _axisPath;
    return File(p.join(path, 'subscriptions.json'));
  }

  void applySettings(CoreSettings next) {
    settings = next;
  }


  Future<bool> initAndStart() async {
    debugPrint("Запуск ядра Mihomo...");
    await getServerEntries();
    if (_selectedServerLink == null && _serversData.isNotEmpty) {
      _selectedServerName = _serversData.first['name'];
      _selectedServerLink = _serversData.first['link'];
    }
    final generated = await _generateMihomoConfig();
    if (!generated) {
      debugPrint("Не удалось сгенерировать конфиг из выбранного сервера");
      return false;
    }
    final ready = await _startMihomoProcess();
    if (!ready) {
      debugPrint("Mihomo не запустился или не открыл порт 2080");
      await _killMihomoProcesses();
      if (_systemProxyEnabled) {
        await _setWindowsSystemProxy(enabled: false);
      }
      return false;
    }
    if (currentMode == modeSysProxy) {
      await _setWindowsSystemProxy(enabled: true);
    } else if (_systemProxyEnabled) {
      await _setWindowsSystemProxy(enabled: false);
    }
    return true;
  }

  Future<void> stop() async {
    debugPrint("Остановка всех процессов ядра");
    await _killMihomoProcesses();
    if (_systemProxyEnabled || currentMode == modeSysProxy) {
      await _setWindowsSystemProxy(enabled: false);
    }
  }

  Future<bool> isServiceAvailable() => WindowsServiceClient.isAvailable();

  Future<bool> isServiceInstalled() => WindowsServiceClient.isServiceInstalled();

  Future<bool> installAndStartService({
    void Function(String step, double progress)? onProgress,
  }) => WindowsServiceClient.installAndStartService(onProgress: onProgress);

  Future<bool> uninstallService() => WindowsServiceClient.uninstallService();

  Future<bool> _startMihomoProcess() async {
    final axisPath = await _axisPath;
    final configPath = p.join(axisPath, 'config.yaml');
    final mihomoPath = await _resolveMihomoBinaryPath(axisPath);
    if (mihomoPath == null) {
      debugPrint("mihomo.exe не найден, пропускаем запуск ядра");
      return false;
    }

    await _killMihomoProcesses();

    if (Platform.isWindows && await WindowsServiceClient.isAvailable()) {
      final startedByService = await WindowsServiceClient.startMihomo(
        exePath: mihomoPath,
        dataDir: axisPath,
        configPath: configPath,
      );
      if (startedByService) {
        _runningViaService = true;
        final ready = await _waitForProxyReady();
        if (ready) {
          await _applySavedSelectors();
        }
        return ready;
      }
    }

    _runningViaService = false;
    _mihomoProcess = await Process.start(
      mihomoPath,
      ['-d', axisPath, '-f', configPath],
      runInShell: false,
    );

    _mihomoStdoutSub = _mihomoProcess?.stdout.transform(utf8.decoder).listen((data) {
      debugPrint("[mihomo] $data");
    });
    _mihomoStderrSub = _mihomoProcess?.stderr.transform(utf8.decoder).listen((data) {
      debugPrint("[mihomo:err] $data");
    });

    // Ждём, пока прокси начнёт принимать соединения, и применяем сохранённые селекторы
    final ready = await _waitForProxyReady();
    if (ready) {
      await _applySavedSelectors();
    }
    return ready;
  }

  Future<void> _killMihomoProcesses() async {
    if (Platform.isWindows && (_runningViaService || await WindowsServiceClient.isAvailable())) {
      await WindowsServiceClient.stopMihomo();
    }
    _runningViaService = false;
    try {
      _mihomoProcess?.kill(ProcessSignal.sigterm);
    } catch (_) {}
    await _mihomoStdoutSub?.cancel();
    await _mihomoStderrSub?.cancel();
    _mihomoStdoutSub = null;
    _mihomoStderrSub = null;
    _mihomoProcess = null;

    try {
      if (Platform.isWindows) {
        await Process.run('taskkill', ['/IM', 'mihomo.exe', '/F']);
      } else if (Platform.isLinux || Platform.isMacOS) {
        await Process.run('pkill', ['-f', 'mihomo']);
      }
    } catch (e) {
      debugPrint("Зачистка mihomo завершилась с предупреждением: $e");
    }
  }

  Future<String?> _resolveMihomoBinaryPath(String axisPath) async {
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      p.join(axisPath, 'mihomo.exe'),
      p.join(executableDir, 'data', 'flutter_assets', 'assets', 'bin', 'mihomo.exe'),
      p.join(executableDir, 'assets', 'bin', 'mihomo.exe'),
    ];

    for (final candidate in candidates) {
      if (await File(candidate).exists()) {
        return candidate;
      }
    }
    return null;
  }


  Future<bool> _generateMihomoConfig() async {
    final path = await _axisPath;
    final configFile = File(p.join(path, 'config.yaml'));
    await _loadSubscriptions();

    final useTun = currentMode == modeTun;
    final customRules = _parseCustomRoutingRules(settings.routingRules);

    final yamlSub = _findActiveYamlSubscription();

    String proxiesSection = '';
    String proxyGroupsSection = '';
    String extraProviderSections = '';
    String geoxSection = '''
geodata-mode: true
geo-auto-update: true
geo-update-interval: 24
geox-url:
  geoip: "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat"
  geosite: "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat"
  mmdb: "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/country.mmdb"''';
    String rulesSection;

    if (yamlSub != null) {
      final parsed = _extractYamlProviderSections(yamlSub['rawYaml'].toString());
      if (parsed == null) return false;
      proxiesSection = parsed.proxiesYaml;
      proxyGroupsSection = parsed.groupsYaml;
      extraProviderSections = parsed.extraSectionsYaml;
      if (parsed.geoxYaml.isNotEmpty) {
        geoxSection = parsed.geoxYaml;
      }
      final combinedRules = [...customRules, ...parsed.rules];
      rulesSection = combinedRules.isEmpty
          ? '  - MATCH,DIRECT'
          : combinedRules.map((r) => '  - $r').join('\n');
    } else {
      final linkBuffer = StringBuffer();
      final proxyNames = <String>[];
      for (final item in _serversData) {
        final name = (item['name'] ?? '').trim();
        final link = (item['link'] ?? '').trim();
        if (name.isEmpty || link.isEmpty) continue;
        final yaml = _buildProxyYamlFromLink(link, name, forceName: true);
        if (yaml != null && yaml.trim().isNotEmpty) {
          linkBuffer.writeln(yaml);
          proxyNames.add(name);
        }
      }
      if (proxyNames.isEmpty) return false;
      proxiesSection = 'proxies:\n${linkBuffer.toString().trimRight()}';
      final groupItems = [...proxyNames.map((n) => '      - "${_escapeYaml(n)}"'), '      - DIRECT'].join('\n');
      proxyGroupsSection = '''
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
$groupItems''';
      final normalizedCustom = customRules.map((r) => _replaceProxyAlias(r, 'PROXY')).toList();
      final hasMatch = normalizedCustom.any((r) => r.toUpperCase().startsWith('MATCH,'));
      final combined = hasMatch ? normalizedCustom : [...normalizedCustom, 'MATCH,PROXY'];
      rulesSection = combined.map((r) => '  - $r').join('\n');
    }

    final String configContent = '''
mixed-port: 2080
allow-lan: false
mode: rule
log-level: info
ipv6: false
external-controller: 127.0.0.1:9090

tcp-fast-open: true
unified-delay: true
keep-alive-interval: 30
find-process-mode: strict
$geoxSection

dns:
  enable: true
  listen: 0.0.0.0:1053
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fake-ip-filter:
    - '*.lan'
    - 'localhost.ptlogin2.qq.com'
  nameserver:
    - ${settings.customDnsEnabled ? settings.dnsPrimary : 'https://1.1.1.1/dns-query'}
    - ${settings.customDnsEnabled ? settings.dnsSecondary : 'https://8.8.8.8/dns-query'}
  fallback:
    - ${settings.customDnsEnabled ? settings.dnsPrimary : '1.1.1.1'}
    - ${settings.customDnsEnabled ? settings.dnsSecondary : '8.8.8.8'}
  default-nameserver:
    - 223.5.5.5
    - 119.29.29.29

${proxiesSection.isNotEmpty ? '$proxiesSection\n' : ''}$proxyGroupsSection
${extraProviderSections.isNotEmpty ? '$extraProviderSections\n' : ''}rules:
$rulesSection
${useTun ? '''
tun:
  enable: true
  stack: system
  auto-route: true
  auto-detect-interface: true
  dns-hijack:
    - any:53
''' : ''}
''';
    String finalConfig = configContent;
    final activeProfile = _findActiveSubscription();
    if (activeProfile != null) {
      final script = (activeProfile['extensionScript'] ?? '').toString();
      final scriptEnabled = activeProfile['extensionScriptEnabled'] != false;
      if (scriptEnabled && script.trim().isNotEmpty) {
        final applied = _applyScriptToConfigYaml(
          yamlText: configContent,
          script: script,
          profileName: (activeProfile['name'] ?? 'Profile').toString(),
          useTun: useTun,
        );
        if (applied != null) {
          finalConfig = applied;
        }
      }
    }

    await configFile.writeAsString(finalConfig);
    debugPrint("Конфиг Mihomo создан в ${configFile.path}");
    return true;
  }

  Map<String, dynamic>? _findActiveSubscription() {
    if (_subscriptions.isEmpty) return null;
    if (_activeSubscriptionId != null && _activeSubscriptionId!.isNotEmpty) {
      for (final sub in _subscriptions) {
        if ((sub['id'] ?? '').toString() == _activeSubscriptionId) {
          return sub;
        }
      }
    }
    return _subscriptions.first;
  }

  dynamic _yamlToJsonValue(dynamic node) {
    if (node is YamlMap) {
      final out = <String, dynamic>{};
      for (final entry in node.entries) {
        out[entry.key.toString()] = _yamlToJsonValue(entry.value);
      }
      return out;
    }
    if (node is YamlList) {
      return node.map(_yamlToJsonValue).toList();
    }
    if (node is Map) {
      return node.map((k, v) => MapEntry(k.toString(), _yamlToJsonValue(v)));
    }
    if (node is List) {
      return node.map(_yamlToJsonValue).toList();
    }
    return node;
  }

  ({Map<String, dynamic>? config, String? error}) _runExtensionScript({
    required Map<String, dynamic> inputConfig,
    required String script,
    required String profileName,
  }) {
    JavascriptRuntime? runtime;
    try {
      runtime = getJavascriptRuntime();
      final encodedConfig = jsonEncode(inputConfig);
      final encodedName = jsonEncode(profileName);
      final wrapper = '''
$script
if (typeof main !== 'function') {
  throw new Error('Function main(config, profileName) is not defined');
}
var __axisCfg = $encodedConfig;
var __axisRes = main(__axisCfg, $encodedName);
if (!__axisRes || typeof __axisRes !== 'object' || Array.isArray(__axisRes)) {
  throw new Error('main(config, profileName) must return a config object');
}
JSON.stringify(__axisRes);
''';
      final evalResult = runtime.evaluate(wrapper);
      if (evalResult.isError) {
        return (config: null, error: evalResult.stringResult);
      }
      final rawJson = evalResult.stringResult.trim();
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        return (config: decoded, error: null);
      }
      if (decoded is Map) {
        return (
          config: decoded.map((k, v) => MapEntry(k.toString(), v)),
          error: null,
        );
      }
      return (config: null, error: 'Script did not return an object');
    } catch (e) {
      return (config: null, error: e.toString());
    } finally {
      runtime?.dispose();
    }
  }

  String? _applyScriptToConfigYaml({
    required String yamlText,
    required String script,
    required String profileName,
    required bool useTun,
  }) {
    try {
      final doc = loadYaml(yamlText);
      final inputMap = _yamlToJsonValue(doc);
      if (inputMap is! Map<String, dynamic>) return null;

      final res = _runExtensionScript(
        inputConfig: inputMap,
        script: script,
        profileName: profileName,
      );
      if (res.config == null) {
        debugPrint('Ошибка скрипта расширения ($profileName): ${res.error}');
        return null;
      }

      final out = Map<String, dynamic>.from(res.config!);
      // Поля, управляемые настройками приложения, всегда сохраняют свои значения.
      out['mixed-port'] = 2080;
      out['external-controller'] = '127.0.0.1:9090';
      if (useTun) {
        out['tun'] = {
          'enable': true,
          'stack': 'system',
          'auto-route': true,
          'auto-detect-interface': true,
          'dns-hijack': ['any:53'],
        };
      }
      return _jsonMapToYaml(out);
    } catch (e) {
      debugPrint('Ошибка применения скрипта расширения: $e');
      return null;
    }
  }

  String _jsonMapToYaml(Map<String, dynamic> map, {int indent = 0}) {
    final buf = StringBuffer();
    final pad = '  ' * indent;
    for (final entry in map.entries) {
      final key = _yamlKey(entry.key);
      final val = entry.value;
      if (val is Map) {
        final typed = val.map((k, v) => MapEntry(k.toString(), v));
        if (typed.isEmpty) {
          buf.writeln('$pad$key: {}');
        } else {
          buf.writeln('$pad$key:');
          buf.write(_jsonMapToYaml(typed, indent: indent + 1));
        }
      } else if (val is List) {
        if (val.isEmpty) {
          buf.writeln('$pad$key: []');
        } else {
          buf.writeln('$pad$key:');
          buf.write(_jsonListToYaml(val, indent: indent + 1));
        }
      } else {
        buf.writeln('$pad$key: ${_yamlScalar(val)}');
      }
    }
    return buf.toString();
  }

  String _jsonListToYaml(List<dynamic> list, {int indent = 0}) {
    final buf = StringBuffer();
    final pad = '  ' * indent;
    for (final item in list) {
      if (item is Map) {
        final typed = item.map((k, v) => MapEntry(k.toString(), v));
        if (typed.isEmpty) {
          buf.writeln('$pad- {}');
        } else {
          final entries = typed.entries.toList();
          final first = entries.first;
          final firstKey = _yamlKey(first.key);
          if (first.value is Map || first.value is List) {
            buf.writeln('$pad- $firstKey:');
            if (first.value is Map) {
              buf.write(
                _jsonMapToYaml(
                  (first.value as Map).map((k, v) => MapEntry(k.toString(), v)),
                  indent: indent + 2,
                ),
              );
            } else {
              buf.write(
                _jsonListToYaml(first.value as List, indent: indent + 2),
              );
            }
          } else {
            buf.writeln('$pad- $firstKey: ${_yamlScalar(first.value)}');
          }
          if (entries.length > 1) {
            final rest = Map<String, dynamic>.fromEntries(entries.skip(1));
            buf.write(_jsonMapToYaml(rest, indent: indent + 1));
          }
        }
      } else if (item is List) {
        if (item.isEmpty) {
          buf.writeln('$pad- []');
        } else {
          buf.writeln('$pad-');
          buf.write(_jsonListToYaml(item, indent: indent + 1));
        }
      } else {
        buf.writeln('$pad- ${_yamlScalar(item)}');
      }
    }
    return buf.toString();
  }

  String _yamlKey(String key) {
    if (RegExp(r'^[A-Za-z0-9_.\-]+$').hasMatch(key)) return key;
    return '"${_escapeYaml(key)}"';
  }

  String _yamlScalar(dynamic val) {
    if (val == null) return 'null';
    if (val is bool || val is num) return val.toString();
    final str = val.toString();
    return '"${_escapeYaml(str)}"';
  }

  Future<String?> validateExtensionScript(
    String script, {
    String profileName = 'Profile',
  }) async {
    if (script.trim().isEmpty) return null;
    await _loadSubscriptions();
    final active = _findActiveSubscription();
    Map<String, dynamic> sample = {
      'dns': <String, dynamic>{'enable': true},
      'proxies': <dynamic>[],
      'proxy-groups': <dynamic>[],
      'rules': <dynamic>['MATCH,DIRECT'],
    };
    if (active != null && (active['rawYaml'] ?? '').toString().isNotEmpty) {
      try {
        final doc = loadYaml(active['rawYaml'].toString());
        final parsed = _yamlToJsonValue(doc);
        if (parsed is Map<String, dynamic>) {
          sample = parsed;
        }
      } catch (_) {}
    }
    final res = _runExtensionScript(
      inputConfig: sample,
      script: script,
      profileName: profileName,
    );
    return res.error;
  }

  Future<void> setSubscriptionScript(
    String subscriptionId,
    String script, {
    bool enabled = true,
  }) async {
    await _loadSubscriptions();
    for (final sub in _subscriptions) {
      if ((sub['id'] ?? '').toString() == subscriptionId) {
        sub['extensionScript'] = script;
        sub['extensionScriptEnabled'] = enabled;
        await _saveSubscriptions();
        return;
      }
    }
  }

  List<String> _parseCustomRoutingRules(String raw) {
    final out = <String>[];
    for (final line in raw.split('\n')) {
      var trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      if (trimmed.startsWith('- ')) {
        trimmed = trimmed.substring(2).trim();
      }
      if (trimmed.isNotEmpty) out.add(trimmed);
    }
    return out;
  }

  String _replaceProxyAlias(String rule, String targetGroup) {
    final parts = rule.split(',');
    if (parts.length < 2) return rule;
    final last = parts.last.trim();
    if (last.toLowerCase() == 'proxy' || last.toLowerCase() == 'axis-auto') {
      parts[parts.length - 1] = targetGroup;
      return parts.join(',');
    }
    return rule;
  }

  ({String proxiesYaml, String groupsYaml, String extraSectionsYaml, String geoxYaml, List<String> rules})?
      _extractYamlProviderSections(String rawYaml) {
    try {
      final doc = loadYaml(rawYaml);
      if (doc is! YamlMap) return null;
      final proxies = doc['proxies'];
      final proxyProviders = doc['proxy-providers'];
      if ((proxies is! YamlList || proxies.isEmpty) && (proxyProviders is! YamlMap || proxyProviders.isEmpty)) {
        return null;
      }

      final proxiesYaml = (proxies is YamlList && proxies.isNotEmpty)
          ? 'proxies:\n${_yamlListToIndentedBlock(proxies)}'
          : '';

      final groups = doc['proxy-groups'];
      final String groupsYaml;
      if (groups is YamlList && groups.isNotEmpty) {
        groupsYaml = 'proxy-groups:\n${_yamlListToIndentedBlock(groups)}';
      } else {
        final names = (proxies is YamlList ? proxies : const [])
            .whereType<YamlMap>()
            .map((m) => (m['name'] ?? '').toString())
            .where((n) => n.isNotEmpty)
            .toList();
        final items = [...names.map((n) => '      - "${_escapeYaml(n)}"'), '      - DIRECT'].join('\n');
        groupsYaml = '''
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
$items''';
      }

      final extraBuf = StringBuffer();
      for (final key in ['proxy-providers', 'rule-providers', 'sniffer', 'hosts']) {
        final val = doc[key];
        if (val is YamlMap && val.isNotEmpty) {
          extraBuf.writeln('$key:');
          _writeYamlValue(extraBuf, val, 2);
        }
      }

      final geoxBuf = StringBuffer();
      for (final key in ['geodata-mode', 'geo-auto-update', 'geo-update-interval', 'geox-url']) {
        final val = doc[key];
        if (val == null) continue;
        if (val is YamlMap) {
          geoxBuf.writeln('$key:');
          _writeYamlValue(geoxBuf, val, 2);
        } else {
          geoxBuf.writeln('$key: ${_formatYamlScalar(val)}');
        }
      }

      final rawRules = doc['rules'];
      final rulesList = <String>[];
      if (rawRules is YamlList) {
        for (final r in rawRules) {
          final s = r.toString().trim();
          if (s.isNotEmpty) rulesList.add(s);
        }
      }
      return (
        proxiesYaml: proxiesYaml,
        groupsYaml: groupsYaml,
        extraSectionsYaml: extraBuf.toString().trimRight(),
        geoxYaml: geoxBuf.toString().trimRight(),
        rules: rulesList,
      );
    } catch (e) {
      debugPrint('YAML provider parse error: $e');
      return null;
    }
  }

  String _yamlListToIndentedBlock(YamlList list) {
    final buf = StringBuffer();
    for (final item in list) {
      _writeYamlListItem(buf, item, 2);
    }
    return buf.toString().trimRight();
  }

  void _writeYamlListItem(StringBuffer buf, dynamic item, int indent) {
    final pad = ' ' * indent;
    if (item is YamlMap || item is Map) {
      final map = item as Map;
      var first = true;
      for (final entry in map.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        final prefix = first ? '$pad- ' : '$pad  ';
        first = false;
        if (val is Map || val is List) {
          buf.writeln('$prefix$key:');
          _writeYamlValue(buf, val, indent + 4);
        } else {
          buf.writeln('$prefix$key: ${_formatYamlScalar(val)}');
        }
      }
    } else {
      buf.writeln('$pad- ${_formatYamlScalar(item)}');
    }
  }

  void _writeYamlValue(StringBuffer buf, dynamic val, int indent) {
    final pad = ' ' * indent;
    if (val is List) {
      for (final item in val) {
        _writeYamlListItem(buf, item, indent);
      }
    } else if (val is Map) {
      for (final entry in val.entries) {
        final k = entry.key.toString();
        final v = entry.value;
        if (v is Map || v is List) {
          buf.writeln('$pad$k:');
          _writeYamlValue(buf, v, indent + 2);
        } else {
          buf.writeln('$pad$k: ${_formatYamlScalar(v)}');
        }
      }
    }
  }

  String _formatYamlScalar(dynamic val) {
    if (val == null) return 'null';
    if (val is bool || val is num) return val.toString();
    final s = val.toString();
    return '"${_escapeYaml(s)}"';
  }


  Future<List<String>> getServers() async {
    final entries = await getServerEntries();
    return entries.map((e) => e.name).toList();
  }

  Future<List<ServerEntry>> getServerEntries() async {
    try {
      final file = await _subFile;
      final customServers = await _loadCustomServers();
      await _loadSubscriptions();
      final subServers = _serversFromSubscriptions();
      List<Map<String, String>> legacySubServers = [];
      if (await file.exists()) {
        final content = await file.readAsString();
        String decoded = content;
        try {
          if (!content.contains('://')) {
            final normalized = base64.normalize(content.trim());
            decoded = utf8.decode(base64.decode(normalized));
          }
        } catch (_) {}

        final lines = decoded.split('\n').where((l) => l.contains('://')).toList();
        legacySubServers = lines.map((link) {
          String name = "Unknown Server";
          try {
            if (link.contains('#')) {
              name = Uri.decodeComponent(link.split('#').last);
            } else {
              final uri = Uri.parse(link);
              name = uri.host;
            }
          } catch (_) {}
          return {"name": name, "link": link, "source": "subscription", "subscriptionId": 'legacy'};
        }).toList();
      }
      _serversData = [...subServers, ...legacySubServers, ...customServers];

      if (_serversData.isNotEmpty) {
        final selectedExists = _serversData.any((s) => s['name'] == _selectedServerName);
        if (!selectedExists) {
          _selectedServerName = _serversData.first['name'] ?? _serversData.first['link'] ?? 'Axis-Proxy';
          _selectedServerLink = _serversData.first['link'];
        }
      } else {
        _selectedServerName = null;
        _selectedServerLink = null;
      }

      return _serversData
          .map((e) => ServerEntry(
                name: e['name']!,
                link: e['link']!,
                isCustom: (e['source'] ?? 'subscription') == 'custom',
                countryCode: _extractCountryCode(e['name']!),
                source: e['source'] ?? 'subscription',
                subscriptionId: e['subscriptionId'],
              ))
          .toList();
    } catch (e) {
      debugPrint("Ошибка загрузки серверов: $e");
      return const [];
    }
  }

  Future<bool> selectServer(String name) async {
    final server = _serversData.firstWhere((s) => s['name'] == name, orElse: () => {});
    if (server.isNotEmpty) {
      final link = server['link'];
      if (link == null || link.isEmpty) return false;
      final testYaml = _buildProxyYamlFromLink(link, server['name'] ?? name);
      if (testYaml == null || testYaml.trim().isEmpty) {
        debugPrint("Сервер $name имеет неподдерживаемый формат ссылки");
        return false;
      }
      _selectedServerName = server['name'];
      _selectedServerLink = link;
      await _generateMihomoConfig();
      debugPrint("Выбран сервер: ${server['name']}");
      return true;
    }
    return false;
  }

  String _escapeYaml(String value) => value.replaceAll('"', '\\"');

  String? _extractCountryCode(String name) {
    final upper = name.toUpperCase();
    final match = RegExp(r'\b([A-Z]{2})\b').firstMatch(upper);
    return match?.group(1);
  }

  String _decodeRemarkFromLink(String link) {
    if (!link.contains('#')) return '';
    try {
      return Uri.decodeComponent(link.split('#').last.trim()).trim();
    } catch (_) {
      return link.split('#').last.trim();
    }
  }

  int _toInt(String? value, [int fallback = 0]) {
    if (value == null || value.isEmpty) return fallback;
    return int.tryParse(value) ?? fallback;
    }

  String? _buildProxyYamlFromLink(String? rawLink, String fallbackName, {bool forceName = false}) {
    if (rawLink == null || rawLink.isEmpty) return null;
    final link = rawLink.trim();
    final scheme = link.split('://').first.toLowerCase();
    final remark = _decodeRemarkFromLink(link);
    final name = _escapeYaml(forceName ? fallbackName : (remark.isNotEmpty ? remark : fallbackName));

    try {
      if (scheme == 'ss') {
        final uri = Uri.parse(link);
        final host = uri.host;
        final port = uri.port;
        final rawUserInfo = uri.userInfo.isNotEmpty ? Uri.decodeComponent(uri.userInfo) : '';
        String method = '';
        String password = '';
        if (rawUserInfo.contains(':')) {
          final parts = rawUserInfo.split(':');
          method = parts.first;
          password = parts.sublist(1).join(':');
        } else if (rawUserInfo.isNotEmpty) {
          final decoded = utf8.decode(base64.decode(base64.normalize(rawUserInfo)));
          final creds = decoded.split(':');
          if (creds.length >= 2) {
            method = creds.first;
            password = creds.sublist(1).join(':');
          }
        }
        if (host.isEmpty || port <= 0 || method.isEmpty) return null;
        return '''
  - name: "$name"
    type: ss
    server: $host
    port: $port
    cipher: ${_escapeYaml(method)}
    password: "${_escapeYaml(password)}"''';
      }

      if (scheme == 'trojan') {
        final uri = Uri.parse(link);
        final password = Uri.decodeComponent(uri.userInfo);
        if (uri.host.isEmpty || uri.port <= 0 || password.isEmpty) return null;
        return '''
  - name: "$name"
    type: trojan
    server: ${uri.host}
    port: ${uri.port}
    password: "${_escapeYaml(password)}"
    udp: true
    sni: "${_escapeYaml(uri.queryParameters['sni'] ?? uri.host)}"
    skip-cert-verify: true''';
      }

      if (scheme == 'vmess') {
        final payload = link.substring('vmess://'.length);
        final decoded = utf8.decode(base64.decode(base64.normalize(payload)));
        final data = jsonDecode(decoded) as Map<String, dynamic>;
        final host = (data['add'] ?? '').toString();
        final port = _toInt((data['port'] ?? '').toString());
        final id = (data['id'] ?? '').toString();
        final tls = (data['tls'] ?? '').toString() == 'tls';
        final network = ((data['net'] ?? 'tcp').toString().isEmpty ? 'tcp' : data['net'].toString());
        final path = (data['path'] ?? '').toString();
        final hostHeader = (data['host'] ?? '').toString();
        if (host.isEmpty || port <= 0 || id.isEmpty) return null;
        final wsBlock = network == 'ws'
            ? '''
    ws-opts:
      path: "${_escapeYaml(path.isEmpty ? '/' : path)}"
      headers:
        Host: "${_escapeYaml(hostHeader.isEmpty ? host : hostHeader)}"'''
            : '';
        final grpcBlock = network == 'grpc'
            ? '''
    grpc-opts:
      grpc-service-name: "${_escapeYaml(path.isEmpty ? 'grpc' : path)}"'''
            : '';
        return '''
  - name: "$name"
    type: vmess
    server: $host
    port: $port
    uuid: "${_escapeYaml(id)}"
    alterId: ${_toInt((data['aid'] ?? '0').toString())}
    cipher: auto
    udp: true
    tls: $tls
    network: ${_escapeYaml(network)}
    servername: "${_escapeYaml((data['sni'] ?? host).toString())}"$wsBlock$grpcBlock''';
      }

      if (scheme == 'vless') {
        final uri = Uri.parse(link);
        final uuid = Uri.decodeComponent(uri.userInfo);
        if (uri.host.isEmpty || uri.port <= 0 || uuid.isEmpty) return null;
        final network = uri.queryParameters['type'] ?? 'tcp';
        final security = uri.queryParameters['security'] ?? '';
        final tlsEnabled = security == 'tls' || security == 'reality';
        final flow = uri.queryParameters['flow'] ?? '';
        final pbk = uri.queryParameters['pbk'] ?? '';
        final sid = uri.queryParameters['sid'] ?? '';
        final flowBlock = flow.isNotEmpty ? '\n    flow: "${_escapeYaml(flow)}"' : '';
        final realityBlock = (security == 'reality' && pbk.isNotEmpty)
            ? '''
    reality-opts:
      public-key: "${_escapeYaml(pbk)}"${sid.isNotEmpty ? '\n      short-id: "${_escapeYaml(sid)}"' : ''}'''
            : '';
        final wsBlock = network == 'ws'
            ? '''
    ws-opts:
      path: "${_escapeYaml(uri.queryParameters['path'] ?? '/')}"
      headers:
        Host: "${_escapeYaml(uri.queryParameters['host'] ?? uri.host)}"'''
            : '';
        final grpcBlock = network == 'grpc'
            ? '''
    grpc-opts:
      grpc-service-name: "${_escapeYaml(uri.queryParameters['serviceName'] ?? 'grpc')}"'''
            : '';
        return '''
  - name: "$name"
    type: vless
    server: ${uri.host}
    port: ${uri.port}
    uuid: "${_escapeYaml(uuid)}"
    udp: true
    network: ${_escapeYaml(network)}
    tls: $tlsEnabled
    servername: "${_escapeYaml(uri.queryParameters['sni'] ?? uri.host)}"$flowBlock
    client-fingerprint: chrome${realityBlock.isNotEmpty ? '\n$realityBlock' : ''}$wsBlock$grpcBlock''';
      }
    } catch (e) {
      debugPrint("Ошибка парсинга сервера: $e");
    }
    return null;
  }

  Future<SubscriptionUpdateResult> updateSubscription(String url) async {
    if (url.isEmpty || !url.startsWith('http')) {
      return const SubscriptionUpdateResult(success: false);
    }
    try {
      final fetched = await _fetchSubscriptionWithFallback(url, timeout: const Duration(seconds: 15));
      if (fetched == null) {
        return const SubscriptionUpdateResult(success: false);
      }
      final file = await _subFile;
      await file.writeAsString(fetched.response.body.trim());
      final servers = await getServers();
      return SubscriptionUpdateResult(
        success: true,
        subscriptionName: _extractSubscriptionName(fetched.response, url),
        serverCount: servers.length,
      );
    } catch (e) {
      debugPrint("Update error: $e");
      return const SubscriptionUpdateResult(success: false);
    }
  }

  Future<List<SubscriptionGroup>> getSubscriptionGroups() async {
    await _loadSubscriptions();
    return _subscriptions.map((sub) {
      final servers = (sub['servers'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((s) => ServerEntry(
                name: (s['name'] ?? '').toString(),
                link: (s['link'] ?? '').toString(),
                isCustom: false,
                source: 'subscription',
                subscriptionId: (sub['id'] ?? '').toString(),
                countryCode: _extractCountryCode((s['name'] ?? '').toString()),
              ))
          .where((s) => s.name.isNotEmpty)
          .toList();
      return SubscriptionGroup(
        id: (sub['id'] ?? '').toString(),
        name: (sub['name'] ?? 'Subscription').toString(),
        url: (sub['url'] ?? '').toString(),
        servers: servers,
        extensionScript: (sub['extensionScript'] ?? '').toString(),
        extensionScriptEnabled: sub['extensionScriptEnabled'] != false,
      );
    }).toList();
  }

  Future<SubscriptionUpdateResult> addSubscription({
    required String url,
    String? customName,
  }) async {
    if (url.isEmpty || !url.startsWith('http')) {
      return const SubscriptionUpdateResult(success: false);
    }
    try {
      final fetched = await _fetchSubscriptionWithFallback(url, timeout: const Duration(seconds: 20));
      if (fetched == null) {
        return const SubscriptionUpdateResult(success: false);
      }

      await _loadSubscriptions();
      final derivedName = customName?.trim().isNotEmpty == true
          ? customName!.trim()
          : _extractSubscriptionName(fetched.response, url);
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      _subscriptions.add({
        'id': id,
        'name': derivedName,
        'url': url,
        'format': fetched.parsed.format,
        if (fetched.parsed.rawYaml != null) 'rawYaml': fetched.parsed.rawYaml,
        'servers': fetched.parsed.servers,
      });
      if (_activeSubscriptionId == null || fetched.parsed.format == 'yaml') {
        _activeSubscriptionId = id;
      }
      await _saveSubscriptions();
      await getServerEntries();
      return SubscriptionUpdateResult(
        success: true,
        subscriptionName: derivedName,
        subscriptionId: id,
        serverCount: fetched.parsed.servers.length,
      );
    } catch (e) {
      debugPrint('Add subscription error: $e');
      return const SubscriptionUpdateResult(success: false);
    }
  }

  Future<void> renameSubscription(String id, String newName) async {
    await _loadSubscriptions();
    for (final sub in _subscriptions) {
      if ((sub['id'] ?? '').toString() == id) {
        sub['name'] = newName;
        break;
      }
    }
    await _saveSubscriptions();
  }

  Future<bool> deleteSubscription(String id) async {
    await _loadSubscriptions();
    final before = _subscriptions.length;
    _subscriptions.removeWhere((sub) => (sub['id'] ?? '').toString() == id);
    if (_subscriptions.length == before) return false;
    await _saveSubscriptions();
    await getServerEntries();
    return true;
  }

  Future<SubscriptionUpdateResult> refreshSubscription(String id) async {
    await _loadSubscriptions();
    final index = _subscriptions.indexWhere((sub) => (sub['id'] ?? '').toString() == id);
    if (index < 0) return const SubscriptionUpdateResult(success: false);
    final sub = _subscriptions[index];
    final url = (sub['url'] ?? '').toString();
    if (url.isEmpty || !url.startsWith('http')) {
      return const SubscriptionUpdateResult(success: false);
    }
    try {
      final fetched = await _fetchSubscriptionWithFallback(url, timeout: const Duration(seconds: 20));
      if (fetched == null) return const SubscriptionUpdateResult(success: false);
      sub['format'] = fetched.parsed.format;
      if (fetched.parsed.rawYaml != null) {
        sub['rawYaml'] = fetched.parsed.rawYaml;
      } else {
        sub.remove('rawYaml');
      }
      sub['servers'] = fetched.parsed.servers;
      await _saveSubscriptions();
      await getServerEntries();
      return SubscriptionUpdateResult(
        success: true,
        subscriptionName: (sub['name'] ?? '').toString(),
        serverCount: fetched.parsed.servers.length,
      );
    } catch (e) {
      debugPrint('Refresh subscription error: $e');
      return const SubscriptionUpdateResult(success: false);
    }
  }

  Future<({http.Response response, ({String format, String? rawYaml, List<Map<String, String>> servers}) parsed})?>
      _fetchSubscriptionWithFallback(String url, {required Duration timeout}) async {
    final uri = Uri.parse(url);
    for (final ua in _subscriptionUserAgents) {
      try {
        final response = await http.get(uri, headers: {'User-Agent': ua}).timeout(timeout);
        if (response.statusCode != 200 || response.body.trim().isEmpty) {
          debugPrint('Subscription fetch ($ua) status=${response.statusCode}');
          continue;
        }
        final parsed = _parseSubscriptionBody(response.body);
        if (parsed != null) {
          return (response: response, parsed: parsed);
        }
        debugPrint('Subscription parse failed for UA=$ua');
      } catch (e) {
        debugPrint('Subscription fetch error ($ua): $e');
      }
    }
    return null;
  }

  ({String format, String? rawYaml, List<Map<String, String>> servers})? _parseSubscriptionBody(String body) {
    // 1. Пробуем распарсить как Mihomo/Clash YAML (с proxies / proxy-groups / proxy-providers).
    try {
      final doc = loadYaml(body);
      if (doc is YamlMap && (doc['proxies'] is YamlList || doc['proxy-providers'] is YamlMap)) {
        final servers = <Map<String, String>>[];
        if (doc['proxies'] is YamlList) {
          for (final item in doc['proxies'] as YamlList) {
            if (item is YamlMap) {
              final name = (item['name'] ?? '').toString().trim();
              if (name.isNotEmpty) {
                servers.add({'name': name, 'link': ''});
              }
            }
          }
        }
        if (servers.isNotEmpty || (doc['proxy-groups'] is YamlList && (doc['proxy-groups'] as YamlList).isNotEmpty)) {
          return (format: 'yaml', rawYaml: body, servers: servers);
        }
      }
    } catch (_) {}

    // 2. Иначе парсим как обычный/base64-список ссылок.
    final normalized = _decodeSubscriptionPayload(body);
    final links = normalized.split('\n').where((l) => l.contains('://')).toList();
    final servers = links.map((link) {
      final remark = _decodeRemarkFromLink(link);
      final name = remark.isNotEmpty ? remark : (Uri.tryParse(link)?.host ?? 'Unknown');
      return {'name': name, 'link': link};
    }).toList();
    if (servers.isEmpty) return null;
    return (format: 'links', rawYaml: null, servers: servers);
  }

  String _decodeSubscriptionPayload(String content) {
    final trimmed = content.trim();
    if (trimmed.contains('://')) {
      return trimmed;
    }
    try {
      return utf8.decode(base64.decode(base64.normalize(trimmed)));
    } catch (_) {
      return trimmed;
    }
  }

  Future<void> _loadSubscriptions() async {
    try {
      final file = await _subscriptionsFile;
      if (!await file.exists()) {
        _subscriptions = [];
        return;
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _subscriptions = decoded.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {
      _subscriptions = [];
    }
  }

  List<Map<String, String>> _serversFromSubscriptions() {
    final out = <Map<String, String>>[];
    for (final sub in _subscriptions) {
      final sid = (sub['id'] ?? '').toString();
      final servers = (sub['servers'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>();
      for (final item in servers) {
        final name = (item['name'] ?? '').toString();
        final link = (item['link'] ?? '').toString();
        if (name.isEmpty || link.isEmpty) continue;
        out.add({'name': name, 'link': link, 'source': 'subscription', 'subscriptionId': sid});
      }
    }
    return out;
  }

  Future<void> _saveSubscriptions() async {
    final file = await _subscriptionsFile;
    await file.writeAsString(jsonEncode(_subscriptions));
  }

  Future<void> setAutoStart(bool enabled) async {
    if (!Platform.isWindows) return;
    final exePath = Platform.resolvedExecutable;
    final key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
    if (enabled) {
      // Путь в кавычках (может содержать пробелы) + проброс -portable, чтобы
      // автозапуск сохранял портативный режим и читал конфиги из папки программы.
      final command = ['"$exePath"', ...AppPaths.launchArgs].join(' ');
      await Process.run('reg', ['add', key, '/v', 'Axis', '/t', 'REG_SZ', '/d', command, '/f']);
    } else {
      await Process.run('reg', ['delete', key, '/v', 'Axis', '/f']);
    }
  }

  Future<bool> isRunningAsAdmin() async {
    if (!Platform.isWindows) return true;
    try {
      final result = await Process.run('net', ['session']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> relaunchAsAdmin() async {
    if (!Platform.isWindows) return true;
    final isAdmin = await isRunningAsAdmin();
    if (isAdmin) return true;
    try {
      final exePath = Platform.resolvedExecutable;
      // Пробрасываем -portable в админ-копию, иначе перезапущенный под UAC
      // процесс потеряет портативный режим и уйдёт читать конфиги в %LOCALAPPDATA%.
      final argList = AppPaths.launchArgs.isEmpty
          ? ''
          : ' -ArgumentList ${AppPaths.launchArgs.map((a) => "'$a'").join(',')}';
      final command = 'Start-Process -FilePath "$exePath"$argList -Verb RunAs';
      await Process.run('powershell', ['-NoProfile', '-Command', command]);
      return true;
    } catch (e) {
      debugPrint('Не удалось запросить права администратора: $e');
      return false;
    }
  }

  String _extractSubscriptionName(http.Response response, String sourceUrl) {
    final profileTitle = response.headers['profile-title'];
    if (profileTitle != null && profileTitle.trim().isNotEmpty) {
      var value = profileTitle.trim();
      // Панели присылают title либо как сырой base64, либо с префиксом "base64:".
      if (value.toLowerCase().startsWith('base64:')) {
        value = value.substring(7).trim();
        try {
          return utf8.decode(base64.decode(base64.normalize(value)));
        } catch (_) {
          return value;
        }
      }
      // Без префикса: декодируем только если это строгое base64 (длина >= 8 и кратна 4).
      if (RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(value) && value.length >= 8 && value.length % 4 == 0) {
        try {
          return utf8.decode(base64.decode(value));
        } catch (_) {
          return value;
        }
      }
      return value;
    }
    final contentDisposition = response.headers['content-disposition'] ?? '';
    final fileNameMatch = RegExp(r'filename="?([^";]+)"?', caseSensitive: false).firstMatch(contentDisposition);
    if (fileNameMatch != null) {
      final name = fileNameMatch.group(1)!.trim();
      if (name.isNotEmpty) {
        try {
          return Uri.decodeComponent(name);
        } catch (_) {
          return name;
        }
      }
    }
    try {
      return Uri.parse(sourceUrl).host;
    } catch (_) {
      return 'Subscription';
    }
  }

  Future<List<Map<String, String>>> _loadCustomServers() async {
    try {
      final file = await _customServersFile;
      if (!await file.exists()) return [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final list = <Map<String, String>>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final name = (item['name'] ?? '').toString();
          final link = (item['link'] ?? '').toString();
          if (name.isEmpty || link.isEmpty) continue;
          list.add({'name': name, 'link': link, 'source': 'custom'});
        }
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveCustomServers() async {
    final custom = _serversData.where((s) => (s['source'] ?? '') == 'custom').toList();
    final file = await _customServersFile;
    await file.writeAsString(jsonEncode(custom.map((e) => {'name': e['name'], 'link': e['link']}).toList()));
  }

  Future<bool> addCustomServer({required String name, required String link}) async {
    final remark = _decodeRemarkFromLink(link);
    final normalizedName = name.trim().isNotEmpty ? name.trim() : (remark.isNotEmpty ? remark : (Uri.tryParse(link)?.host ?? 'Unknown Server'));
    final validated = _buildProxyYamlFromLink(link, normalizedName);
    if (validated == null || validated.isEmpty) return false;
    final current = await getServerEntries();
    final exists = current.any((s) => s.name == normalizedName);
    if (exists) return false;
    _serversData.add({'name': normalizedName, 'link': link, 'source': 'custom'});
    await _saveCustomServers();
    return true;
  }

  Future<bool> renameCustomServer({
    required ServerEntry entry,
    required String newName,
    required String fallbackNameFromLink,
  }) async {
    if (entry.source != 'custom') return false;

    final trimmed = newName.trim();
    final normalizedName = trimmed.isNotEmpty ? trimmed : fallbackNameFromLink.trim();
    if (normalizedName.isEmpty) return false;

    // Валидация формата (чтобы не разрешить имя, с которым ссылка не парсится)
    final validated = _buildProxyYamlFromLink(entry.link, normalizedName);
    if (validated == null || validated.trim().isEmpty) return false;

    await getServerEntries();

    // Проверяем коллизии имён только среди custom
    final currentEntries = await getServerEntries();
    final nameTakenByOther = currentEntries.any(
      (s) => s.source == 'custom' && s.name == normalizedName && s.link != entry.link,
    );
    if (nameTakenByOther) return false;

    final beforeSelectedName = _selectedServerName;
    final targetName = entry.name;

    var renamed = false;
    for (final item in _serversData) {
      if ((item['source'] ?? '') != 'custom') continue;
      if (item['name'] == targetName && item['link'] == entry.link) {
        item['name'] = normalizedName;
        renamed = true;
        break;
      }
    }
    if (!renamed) return false;

    await _saveCustomServers();

    // обновим локальные поля выбранного сервера, чтобы UI не сломался
    if (_selectedServerName == beforeSelectedName && beforeSelectedName == entry.name) {
      _selectedServerName = normalizedName;
      _selectedServerLink = entry.link;
      await _generateMihomoConfig();
    }

    return true;
  }

  Future<bool> deleteServer(ServerEntry entry) async {
    await getServerEntries();
    if (entry.source == 'custom') {
      final before = _serversData.length;
      _serversData.removeWhere((s) => (s['source'] ?? '') == 'custom' && s['name'] == entry.name);
      if (_selectedServerName == entry.name) {
        _selectedServerName = null;
        _selectedServerLink = null;
      }
      await _saveCustomServers();
      await getServerEntries();
      return _serversData.length != before;
    }
    if ((entry.subscriptionId ?? '').isEmpty) return false;
    await _loadSubscriptions();
    var removed = false;
    for (final sub in _subscriptions) {
      if ((sub['id'] ?? '').toString() != entry.subscriptionId) continue;
      final servers = (sub['servers'] as List<dynamic>? ?? []).toList();
      final before = servers.length;
      servers.removeWhere((item) {
        if (item is! Map<String, dynamic>) return false;
        return (item['name'] ?? '').toString() == entry.name && (item['link'] ?? '').toString() == entry.link;
      });
      sub['servers'] = servers;
      removed = before != servers.length;
      break;
    }
    if (!removed) return false;
    if (_selectedServerName == entry.name) {
      _selectedServerName = null;
      _selectedServerLink = null;
    }
    await _saveSubscriptions();
    await getServerEntries();
    return true;
  }

  Map<String, (String, int)> _extractYamlProxyEndpoints() {
    final endpoints = <String, (String, int)>{};
    final yamlSub = _findActiveYamlSubscription();
    if (yamlSub == null) return endpoints;
    try {
      final doc = loadYaml(yamlSub['rawYaml'].toString());
      if (doc is YamlMap && doc['proxies'] is YamlList) {
        for (final item in doc['proxies'] as YamlList) {
          if (item is! YamlMap) continue;
          final name = (item['name'] ?? '').toString().trim();
          final host = (item['server'] ?? '').toString().trim();
          final port = int.tryParse((item['port'] ?? '').toString()) ?? 0;
          if (name.isNotEmpty && host.isNotEmpty && port > 0) {
            endpoints[name] = (host, port);
          }
        }
      }
    } catch (_) {}
    return endpoints;
  }

  Future<int?> pingServer(
    String serverName,
    String pingMode, {
    Map<String, (String, int)>? yamlEndpoints,
  }) async {
    if (isRunning && pingMode == 'proxy') {
      final delay = await testProxyDelay(serverName);
      if (delay != null) return delay;
    }

    if (_serversData.isEmpty) {
      await getServerEntries();
    }
    Map<String, String>? server;
    for (final item in _serversData) {
      if (item['name'] == serverName) {
        server = item;
        break;
      }
    }

    final link = server?['link'] ?? '';
    final endpoint = link.isNotEmpty
        ? _extractEndpointFromLink(link)
        : (yamlEndpoints ?? _extractYamlProxyEndpoints())[serverName];

    if (endpoint == null) {
      if (isRunning) return await testProxyDelay(serverName) ?? 0;
      return 0;
    }

    if (pingMode == 'icmp') {
      final v = await _icmpPing(endpoint.$1);
      return v ?? 0;
    }

    if (pingMode == 'proxy') {
      final v = await _proxyTcpPing(endpoint.$1, endpoint.$2);
      return v ?? 0;
    }

    final v = await _tcpPing(endpoint.$1, endpoint.$2);
    return v ?? 0;
  }

  Future<Map<String, int?>> pingAllServers(String pingMode) async {
    await _loadSubscriptions();
    final yamlEndpoints = _extractYamlProxyEndpoints();
    final list = await getServerEntries();
    final names = <String>{
      ...list.map((s) => s.name),
      ...yamlEndpoints.keys,
    }.toList();

    final results = <String, int?>{};
    const batchSize = 8;
    for (var i = 0; i < names.length; i += batchSize) {
      final batch = names.skip(i).take(batchSize).toList();
      final batchEntries = await Future.wait(
        batch.map(
          (name) => pingServer(name, pingMode, yamlEndpoints: yamlEndpoints)
              .then((ping) => MapEntry(name, ping)),
        ),
      );
      for (final entry in batchEntries) {
        results[entry.key] = entry.value;
      }
    }
    return results;
  }

  (String, int)? _extractEndpointFromLink(String link) {
    try {
      final scheme = link.split('://').first.toLowerCase();
      if (scheme == 'vmess') {
        final payload = link.substring('vmess://'.length);
        final decoded = utf8.decode(base64.decode(base64.normalize(payload)));
        final data = jsonDecode(decoded) as Map<String, dynamic>;
        final host = (data['add'] ?? '').toString();
        final port = int.tryParse((data['port'] ?? '').toString()) ?? 0;
        if (host.isEmpty || port <= 0) return null;
        return (host, port);
      }
      final uri = Uri.parse(link);
      if (uri.host.isEmpty || uri.port <= 0) return null;
      return (uri.host, uri.port);
    } catch (_) {
      return null;
    }
  }

  Future<int?> _tcpPing(String host, int port) async {
    const attempts = 3;
    final results = <int?>[];
    
    for (int i = 0; i < attempts; i++) {
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
        sw.stop();
        socket.destroy();
        results.add(sw.elapsedMilliseconds);
      } catch (_) {
        results.add(null);
      }
      
      // Small delay between attempts
      if (i < attempts - 1) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }
    
    // Calculate average of successful attempts
    final validResults = results.where((r) => r != null).cast<int>().toList();
    if (validResults.isEmpty) return null;
    
    final average = validResults.reduce((a, b) => a + b) / validResults.length;
    return average.round();
  }

  /// Пинг в режиме "через прокси".
  /// Сейчас делаем его максимально стабильным: измеряем TCP-отклик на (host, port).
  /// Это устраняет ситуации, когда прямой TCP работал, а "proxy-пинг" начинал таймаутиться
  /// из-за отсутствия корректной реализации проксирования ping’а на уровне приложения.
  Future<int?> _proxyTcpPing(String host, int port) async {
    return _tcpPing(host, port);
  }

  Future<int?> _icmpPing(String host) async {
    try {
      final result = await Process.run('ping', Platform.isWindows ? ['-n', '1', '-w', '2000', host] : ['-c', '1', '-W', '2', host]);
      final text = '${result.stdout}\n${result.stderr}';
      final match = RegExp(r'time[=<]?\s*(\d+)', caseSensitive: false).firstMatch(text) ??
          RegExp(r'время[=<]?\s*(\d+)', caseSensitive: false).firstMatch(text);
      if (match == null) return null;
      return int.tryParse(match.group(1)!);
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo> fetchPublicIP() async {
    try {
      // В режимах системного/локального прокси и TUN запрашиваем IP только через локальный прокси.
      // Прямой запрос вне туннеля вернул бы домашний IP, что неверно.
      if (currentMode == modeSysProxy || currentMode == modeProxy || currentMode == modeTun) {
        final viaProxy = await _fetchIpInfoViaLocalProxy();
        return viaProxy ?? const IpInfo('...', null);
      }

      // Fallback для гипотетических других режимов (не используются).
      final viaProxy = await _fetchIpInfoViaLocalProxy();
      if (viaProxy != null) {
        return viaProxy;
      }
      final direct = await _fetchIpInfoDirect();
      if (direct != null) {
        return direct;
      }
      return const IpInfo('...', null);
    } catch (_) {
      return const IpInfo('...', null);
    }
  }

  Future<IpInfo?> _fetchSingleIpApi(HttpClient client, Uri api) async {
    try {
      final req = await client.getUrl(api).timeout(const Duration(seconds: 4));
      req.headers.set(HttpHeaders.userAgentHeader, 'Axis/2.0');
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        return null;
      }
      final body = (await utf8.decoder.bind(res).join()).trim();
      return _parseIpFromApiBody(body);
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> _fetchIpInfoViaLocalProxy() async {
    final client = HttpClient();
    try {
      client.findProxy = (uri) => "PROXY 127.0.0.1:2080";
      client.connectionTimeout = const Duration(seconds: 4);
      final geoApis = <Uri>[
        Uri.parse('https://ipwho.is/'),
        Uri.parse('https://api.myip.com'),
        Uri.parse('https://ipapi.co/json/'),
        Uri.parse('https://api.ip.sb/geoip'),
      ];

      final completer = Completer<IpInfo?>();
      var pending = geoApis.length;
      for (final api in geoApis) {
        _fetchSingleIpApi(client, api).then((info) {
          if (info != null && !completer.isCompleted) {
            completer.complete(info);
            return;
          }
          pending--;
          if (pending == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        });
      }

      final geoResult = await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      if (geoResult != null) return geoResult;

      // Fallback на быстрый IP-only сервис, если geo-провайдеры ограничили запросы.
      return await _fetchSingleIpApi(
        client,
        Uri.parse('https://api.ipify.org?format=json'),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<IpInfo?> _fetchIpInfoDirect() async {
    final apis = <Uri>[
      Uri.parse('https://ipwho.is/'),
      Uri.parse('https://api.myip.com'),
      Uri.parse('https://api.ipify.org?format=json'),
    ];
    for (final api in apis) {
      try {
        final res = await http.get(api).timeout(const Duration(seconds: 5));
        if (res.statusCode != 200) {
          continue;
        }
        final parsed = _parseIpFromApiBody(res.body);
        if (parsed != null) {
          return parsed;
        }
      } catch (_) {}
    }
    return null;
  }

  IpInfo? _parseIpFromApiBody(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final ip = (decoded['ip'] ?? decoded['query'] ?? '').toString().trim();
        if (ip.isEmpty || ip == '0.0.0.0' || ip == 'null') {
          return null;
        }
        final country = (decoded['cc'] ??
                decoded['country_code'] ??
                decoded['countryCode'] ??
                decoded['country'] ??
                decoded['country_name'] ??
                '')
            .toString()
            .trim();
        String? code;
        if (country.isNotEmpty && country != 'null') {
          if (country.length == 2 && RegExp(r'^[A-Za-z]{2}$').hasMatch(country)) {
            code = country.toUpperCase();
          } else {
            code = _countryNameToCode(country);
          }
        }
        return IpInfo(ip, code);
      }
    } catch (_) {}

    final rawIp = trimmed.replaceAll('"', '');
    final isIpLike = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(rawIp);
    return isIpLike ? IpInfo(rawIp, null) : null;
  }

  static const Map<String, String> _countryNameMap = {
    'russia': 'RU', 'united states': 'US', 'china': 'CN', 'germany': 'DE',
    'france': 'FR', 'japan': 'JP', 'south korea': 'KR', 'united kingdom': 'GB',
    'canada': 'CA', 'australia': 'AU', 'netherlands': 'NL', 'singapore': 'SG',
    'brazil': 'BR', 'india': 'IN', 'ukraine': 'UA', 'poland': 'PL',
    'spain': 'ES', 'italy': 'IT', 'sweden': 'SE', 'norway': 'NO',
    'finland': 'FI', 'turkey': 'TR', 'thailand': 'TH', 'vietnam': 'VN',
    'indonesia': 'ID', 'malaysia': 'MY', 'hong kong': 'HK', 'taiwan': 'TW',
  };

  String? _countryNameToCode(String name) {
    final lower = name.toLowerCase().trim();
    return _countryNameMap[lower];
  }

  Future<bool> _waitForProxyReady({Duration timeout = const Duration(seconds: 6)}) async {
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < timeout) {
      try {
        final socket = await Socket.connect('127.0.0.1', 2080, timeout: const Duration(milliseconds: 200));
        socket.destroy();
        return true;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }
    return false;
  }

  /// Сбрасывает зависший системный прокси, если приложение ранее завершилось аварийно
  /// и оставило `127.0.0.1:2080` включённым при неработающем ядре.
  Future<void> cleanupStaleSystemProxy() async {
    if (!Platform.isWindows || isRunning) return;
    try {
      const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      final enableRes = await Process.run('reg', ['query', key, '/v', 'ProxyEnable']);
      final serverRes = await Process.run('reg', ['query', key, '/v', 'ProxyServer']);
      final enableOut = enableRes.stdout.toString();
      final serverOut = serverRes.stdout.toString();
      final isEnabled = enableOut.contains('0x1');
      final isAxisProxy = serverOut.contains('127.0.0.1:2080');
      if (isEnabled && isAxisProxy) {
        final portOpen = await _waitForProxyReady(timeout: const Duration(milliseconds: 250));
        if (!portOpen) {
          await _setWindowsSystemProxy(enabled: false);
        }
      }
    } catch (e) {
      debugPrint('Ошибка проверки устаревшего системного прокси: $e');
    }
  }

  void _notifyWinInetProxyChanged() {
    if (!Platform.isWindows) return;
    try {
      final wininet = ffi.DynamicLibrary.open('wininet.dll');
      final internetSetOption = wininet.lookupFunction<
          ffi.Int32 Function(
            ffi.Pointer<ffi.Void>,
            ffi.Uint32,
            ffi.Pointer<ffi.Void>,
            ffi.Uint32,
          ),
          int Function(
            ffi.Pointer<ffi.Void>,
            int,
            ffi.Pointer<ffi.Void>,
            int,
          )>('InternetSetOptionW');
      // 95 = INTERNET_OPTION_PROXY_SETTINGS_CHANGED (Win10/11),
      // 39 = INTERNET_OPTION_SETTINGS_CHANGED, 37 = INTERNET_OPTION_REFRESH.
      internetSetOption(ffi.nullptr, 95, ffi.nullptr, 0);
      internetSetOption(ffi.nullptr, 39, ffi.nullptr, 0);
      internetSetOption(ffi.nullptr, 37, ffi.nullptr, 0);
    } catch (e) {
      debugPrint('WinINet InternetSetOptionW error: $e');
    }
  }

  Future<void> _setWindowsSystemProxy({required bool enabled}) async {
    if (!Platform.isWindows) return;
    try {
      const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      if (enabled) {
        await Future.wait([
          Process.run('reg', ['add', key, '/v', 'ProxyServer', '/t', 'REG_SZ', '/d', '127.0.0.1:2080', '/f']),
          Process.run('reg', ['add', key, '/v', 'ProxyOverride', '/t', 'REG_SZ', '/d', _proxyBypassList, '/f']),
        ]);
      }
      final res = await Process.run('reg', [
        'add',
        key,
        '/v',
        'ProxyEnable',
        '/t',
        'REG_DWORD',
        '/d',
        enabled ? '1' : '0',
        '/f',
      ]);
      if (res.exitCode != 0) {
        debugPrint('Не удалось записать ProxyEnable=${enabled ? 1 : 0}: ${res.stderr}');
      }
      _systemProxyEnabled = enabled;
      _notifyWinInetProxyChanged();
    } catch (e) {
      debugPrint('Не удалось изменить системный прокси: $e');
    }
  }

  /// Возвращает список селекторов Mihomo: при запущенном ядре — живое состояние
  /// с external-controller (127.0.0.1:9090), иначе — из локального конфига провайдера.
  /// Скрытые группы (`hidden: true`) исключаются, порядок берётся из YAML провайдера.
  Future<List<MihomoSelectorGroup>> getSelectors() async {
    await _loadSubscriptions();
    final yamlSub = _findActiveYamlSubscription();

    final yamlOrder = <String>[];
    final yamlHidden = <String>{};
    if (yamlSub != null) {
      try {
        final doc = loadYaml(yamlSub['rawYaml'].toString());
        if (doc is YamlMap && doc['proxy-groups'] is YamlList) {
          for (final g in doc['proxy-groups'] as YamlList) {
            if (g is! YamlMap) continue;
            final name = (g['name'] ?? '').toString();
            if (name.isEmpty) continue;
            yamlOrder.add(name);
            if (g['hidden'] == true) {
              yamlHidden.add(name);
            }
          }
        }
      } catch (_) {}
    }

    if (isRunning) {
      try {
        final res = await http
            .get(Uri.parse('$_controllerBaseUrl/proxies'))
            .timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic> && decoded['proxies'] is Map) {
            final proxies = decoded['proxies'] as Map<String, dynamic>;
            const groupTypes = {'Selector', 'URLTest', 'Fallback', 'LoadBalance'};
            final out = <MihomoSelectorGroup>[];
            for (final entry in proxies.entries) {
              if (entry.key == 'GLOBAL') continue;
              final val = entry.value;
              if (val is! Map<String, dynamic>) continue;
              final type = (val['type'] ?? '').toString();
              if (!groupTypes.contains(type)) continue;
              final isHidden = val['hidden'] == true || yamlHidden.contains(entry.key);
              if (isHidden) continue;
              final all = (val['all'] as List<dynamic>? ?? []).map((e) => e.toString()).toList();
              final now = val['now']?.toString();
              out.add(MihomoSelectorGroup(
                name: entry.key,
                type: type,
                now: now,
                all: all,
                isSelectable: type == 'Selector',
                hidden: false,
              ));
            }
            if (yamlOrder.isNotEmpty) {
              out.sort((a, b) {
                final ia = yamlOrder.indexOf(a.name);
                final ib = yamlOrder.indexOf(b.name);
                final ra = ia < 0 ? 999999 : ia;
                final rb = ib < 0 ? 999999 : ib;
                return ra.compareTo(rb);
              });
            }
            if (out.isNotEmpty) return out;
          }
        }
      } catch (_) {}
    }

    if (yamlSub != null) {
      try {
        final doc = loadYaml(yamlSub['rawYaml'].toString());
        if (doc is YamlMap && doc['proxy-groups'] is YamlList) {
          final groups = doc['proxy-groups'] as YamlList;
          final out = <MihomoSelectorGroup>[];
          for (final g in groups) {
            if (g is! YamlMap) continue;
            final name = (g['name'] ?? '').toString();
            final isHidden = g['hidden'] == true;
            if (name.isEmpty || isHidden) continue;
            final rawType = (g['type'] ?? 'select').toString();
            final all = (g['proxies'] as YamlList? ?? YamlList()).map((e) => e.toString()).toList();
            final savedNow = _selectorSelections[name];
            out.add(MihomoSelectorGroup(
              name: name,
              type: rawType,
              now: (savedNow != null && all.contains(savedNow)) ? savedNow : (all.isNotEmpty ? all.first : null),
              all: all,
              isSelectable: rawType == 'select',
              hidden: false,
            ));
          }
          if (out.isNotEmpty) return out;
        }
      } catch (_) {}
    }

    final entries = await getServerEntries();
    if (entries.isEmpty) return const [];
    final allNames = [...entries.map((e) => e.name), 'DIRECT'];
    final savedNow = _selectorSelections['PROXY'];
    return [
      MihomoSelectorGroup(
        name: 'PROXY',
        type: 'select',
        now: (savedNow != null && allNames.contains(savedNow)) ? savedNow : allNames.first,
        all: allNames,
        isSelectable: true,
      ),
    ];
  }

  /// Переключает узел внутри селектора: сохраняет выбор и при активном ядре
  /// применяет на лету через Mihomo API без перезапуска процесса.
  Future<bool> selectInSelector(String groupName, String nodeName) async {
    _selectorSelections[groupName] = nodeName;
    if (!isRunning) return true;
    try {
      final encodedGroup = Uri.encodeComponent(groupName);
      final res = await http
          .put(
            Uri.parse('$_controllerBaseUrl/proxies/$encodedGroup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'name': nodeName}),
          )
          .timeout(const Duration(seconds: 3));
      if (res.statusCode != 204 && res.statusCode != 200) {
        debugPrint('Selector switch HTTP ${res.statusCode}: ${res.body}');
        return false;
      }
      // Закрываем старые keep-alive соединения, чтобы трафик и проверка IP сразу пошли через новый узел.
      try {
        await http.delete(Uri.parse('$_controllerBaseUrl/connections')).timeout(const Duration(seconds: 1));
      } catch (_) {}
      return true;
    } catch (e) {
      debugPrint('Selector switch failed ($groupName -> $nodeName): $e');
      return false;
    }
  }

  Future<void> _applySavedSelectors() async {
    for (final entry in _selectorSelections.entries) {
      await selectInSelector(entry.key, entry.value);
    }
  }

  /// Замеряет задержку узла через Mihomo external-controller (при запущенном ядре).
  Future<int?> testProxyDelay(String proxyName) async {
    if (!isRunning) return null;
    try {
      final encoded = Uri.encodeComponent(proxyName);
      final res = await http
          .get(Uri.parse('$_controllerBaseUrl/proxies/$encoded/delay?timeout=4000&url=http://www.gstatic.com/generate_204'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return 0;
      final data = jsonDecode(res.body);
      if (data is Map<String, dynamic> && data['delay'] is num) {
        return (data['delay'] as num).toInt();
      }
      return 0;
    } catch (_) {
      return 0;
    }
  }
}
