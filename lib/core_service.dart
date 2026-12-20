import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:http/http.dart' as http;
import 'package:yaml/yaml.dart';
import 'package:flutter_js/flutter_js.dart';
import 'app_paths.dart';
import 'platform/axis_platform.dart';
import 'services/core_restart_policy.dart';
import 'services/port_conflict_detector.dart';
import 'services/yaml_profile_service.dart';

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
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final int? expireTimestamp;
  final int? lastUpdatedAt;

  const SubscriptionGroup({
    required this.id,
    required this.name,
    required this.url,
    required this.servers,
    this.extensionScript = '',
    this.extensionScriptEnabled = true,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireTimestamp,
    this.lastUpdatedAt,
  });

  bool get hasActiveScript =>
      extensionScriptEnabled && extensionScript.trim().isNotEmpty;

  int get usedBytes => (uploadBytes ?? 0) + (downloadBytes ?? 0);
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
  final String routingMode;
  final bool allowLan;
  final bool ipv6;
  final int mixedPort;
  final String logLevel;
  final String splitTunnelMode;
  final List<String> splitTunnelItems;

  const CoreSettings({
    this.tunEnabled = false,
    this.customDnsEnabled = false,
    this.dnsPrimary = '1.1.1.1',
    this.dnsSecondary = '8.8.8.8',
    this.routingRules = '',
    this.routingMode = 'rule',
    this.allowLan = false,
    this.ipv6 = false,
    this.mixedPort = 2080,
    this.logLevel = 'info',
    this.splitTunnelMode = 'off',
    this.splitTunnelItems = const [],
  });

  CoreSettings copyWith({
    bool? tunEnabled,
    bool? customDnsEnabled,
    String? dnsPrimary,
    String? dnsSecondary,
    String? routingRules,
    String? routingMode,
    bool? allowLan,
    bool? ipv6,
    int? mixedPort,
    String? logLevel,
    String? splitTunnelMode,
    List<String>? splitTunnelItems,
  }) {
    return CoreSettings(
      tunEnabled: tunEnabled ?? this.tunEnabled,
      customDnsEnabled: customDnsEnabled ?? this.customDnsEnabled,
      dnsPrimary: dnsPrimary ?? this.dnsPrimary,
      dnsSecondary: dnsSecondary ?? this.dnsSecondary,
      routingRules: routingRules ?? this.routingRules,
      routingMode: routingMode ?? this.routingMode,
      allowLan: allowLan ?? this.allowLan,
      ipv6: ipv6 ?? this.ipv6,
      mixedPort: mixedPort ?? this.mixedPort,
      logLevel: logLevel ?? this.logLevel,
      splitTunnelMode: splitTunnelMode ?? this.splitTunnelMode,
      splitTunnelItems: splitTunnelItems ?? this.splitTunnelItems,
    );
  }
}

class MihomoConnectionInfo {
  final String id;
  final String host;
  final String port;
  final String network;
  final String process;
  final List<String> chains;
  final String rule;
  final int upload;
  final int download;

  const MihomoConnectionInfo({
    required this.id,
    required this.host,
    required this.port,
    required this.network,
    required this.process,
    required this.chains,
    required this.rule,
    required this.upload,
    required this.download,
  });
}

class MihomoConnectionsSnapshot {
  final int downloadTotal;
  final int uploadTotal;
  final List<MihomoConnectionInfo> connections;

  const MihomoConnectionsSnapshot({
    required this.downloadTotal,
    required this.uploadTotal,
    required this.connections,
  });
}

class MihomoLogEntry {
  final String level;
  final String message;
  final DateTime time;

  const MihomoLogEntry({
    required this.level,
    required this.message,
    required this.time,
  });
}

class CoreService {
  static const String modeTun = 'TUN';
  static const String modeSysProxy = 'Системный прокси';
  static const String modeProxy = 'Просто прокси';
  static const String _controllerBaseUrl = 'http://127.0.0.1:9090';

  // Запрашиваем подписку сначала с Clash/Mihomo UA (для YAML с селекторами),
  // а если панель не отдаёт 200 или конфиг — делаем fallback на mihomo и v2rayN.
  static const List<String> _subscriptionUserAgents = [
    'clash-verge/v2.0.0',
    'mihomo/1.19.0',
    'v2rayN/6.45',
  ];

  final AxisPlatform _platform = AxisPlatform.instance;
  late String currentMode =
      _platform.supportsProxyModes ? modeTun : modeProxy;
  List<Map<String, String>> _serversData = [];
  List<Map<String, dynamic>> _subscriptions = [];
  String? _selectedServerName;
  String? _selectedServerLink;
  String? _activeSubscriptionId;
  Map<String, String> _selectorSelections = {};
  VoidCallback? onUnexpectedStop;
  CoreSettings settings = const CoreSettings();
  final CoreRestartPolicy _restartPolicy = const CoreRestartPolicy();
  int? _activeMixedPortOverride;
  int _restartAttempts = 0;
  DateTime? _lastRestartAttempt;
  bool _isRestartingCore = false;
  bool _manualStopping = false;
  String? _cachedCoreVersion;

  String? get selectedServerName => _selectedServerName;
  String? get activeSubscriptionId => _activeSubscriptionId;
  bool get isRunning => _platform.isCoreRunning;
  // Android VpnService (hev-socks5-tunnel) hardcodes SOCKS5 port 2080, so
  // custom mixed-port is only active on platforms with proxy modes (Windows).
  int get effectiveMixedPort => _platform.supportsProxyModes
      ? (_activeMixedPortOverride ?? settings.mixedPort.clamp(1024, 65535))
      : 2080;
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
    if (!isRunning || next.mixedPort != settings.mixedPort) {
      _activeMixedPortOverride = null;
    }
    settings = next;
    unawaited(_platform.updateSplitTunnelConfig(
      next.splitTunnelMode,
      next.splitTunnelItems,
    ));
  }


  Future<bool> initAndStart() async {
    debugPrint("Запуск ядра Mihomo...");
    _manualStopping = false;
    _restartAttempts = 0;
    _activeMixedPortOverride = null;
    await getServerEntries();
    if (_selectedServerLink == null && _serversData.isNotEmpty) {
      _selectedServerName = _serversData.first['name'];
      _selectedServerLink = _serversData.first['link'];
    }
    if (_platform.supportsProxyModes) {
      final preferredPort = settings.mixedPort.clamp(1024, 65535);
      if (!await PortConflictDetector.isPortAvailable(preferredPort)) {
        final fallbackPort = await PortConflictDetector.findAvailablePort(
          preferredPort: preferredPort,
          maxOffset: 20,
        );
        if (fallbackPort != null && fallbackPort != preferredPort) {
          _activeMixedPortOverride = fallbackPort;
          debugPrint(
            'Порт $preferredPort занят, временно используем свободный порт $fallbackPort',
          );
        }
      }
    }
    final generated = await _generateMihomoConfig();
    if (!generated) {
      debugPrint("Не удалось сгенерировать конфиг из выбранного сервера");
      return false;
    }
    final ready = await _startMihomoProcess();
    if (!ready) {
      debugPrint("Mihomo не запустился или не открыл порт $effectiveMixedPort");
      await _killMihomoProcesses();
      await _platform.onAfterCoreStopped();
      return false;
    }
    final postOk = await _platform.onAfterCoreStarted(
      currentMode,
      mixedPort: effectiveMixedPort,
    );
    if (!postOk) {
      debugPrint("Не удалось активировать системный VPN/прокси");
      await _killMihomoProcesses();
      return false;
    }
    return true;
  }

  Future<void> stop() async {
    debugPrint("Остановка всех процессов ядра");
    _manualStopping = true;
    _restartAttempts = 0;
    try {
      await _platform.onAfterCoreStopped();
      await _killMihomoProcesses();
    } finally {
      _activeMixedPortOverride = null;
      _manualStopping = false;
    }
  }

  Future<bool> isVpnOrCoreAlive() => _platform.isVpnOrCoreAlive();

  Future<DateTime?> getConnectedSince() => _platform.getConnectedSince();

  bool get supportsSplitTunnelManualAdd => _platform.supportsSplitTunnelManualAdd;

  Future<List<SplitTunnelEntry>> listSplitTunnelEntries() =>
      _platform.listSplitTunnelEntries();

  Future<void> updateActiveServer(String? serverName) =>
      _platform.updateActiveServer(serverName);

  Future<bool> isServiceAvailable() => _platform.isServiceAvailable();

  Future<bool> isServiceInstalled() => _platform.isServiceInstalled();

  Future<bool> installAndStartService({
    void Function(String step, double progress)? onProgress,
  }) =>
      _platform.installAndStartService(onProgress: onProgress);

  Future<bool> uninstallService() => _platform.uninstallService();

  Future<bool> _startMihomoProcess() async {
    final axisPath = await _axisPath;
    final configPath = p.join(axisPath, 'config.yaml');
    final mihomoPath = await _platform.resolveMihomoBinaryPath(axisPath);
    if (mihomoPath == null) {
      debugPrint("Бинарник Mihomo не найден, пропускаем запуск ядра");
      return false;
    }

    final ready = await _platform.startCoreProcess(
      mihomoPath: mihomoPath,
      dataDir: axisPath,
      configPath: configPath,
      waitForReady: _waitForProxyReady,
      onStdout: (data) => debugPrint("[mihomo] $data"),
      onStderr: (data) => debugPrint("[mihomo:err] $data"),
      onUnexpectedExit: (code) async {
        await _handleUnexpectedCoreExit(code);
      },
    );
    if (ready) {
      await _applySavedSelectors();
    }
    return ready;
  }

  Future<void> _handleUnexpectedCoreExit(int code) async {
    if (_manualStopping || _isRestartingCore) return;
    final now = DateTime.now();
    final nextAttempt = _restartPolicy.nextAttemptCount(
      currentAttempts: _restartAttempts,
      lastAttempt: _lastRestartAttempt,
      now: now,
    );
    if (_restartPolicy.canRestart(nextAttempt)) {
      _restartAttempts = nextAttempt;
      _lastRestartAttempt = now;
      _isRestartingCore = true;
      final backoff = _restartPolicy.delayForAttempt(nextAttempt);
      debugPrint(
        'Mihomo завершился неожиданно (code=$code), перезапуск $_restartAttempts/${_restartPolicy.maxAttempts} через ${backoff.inMilliseconds}ms...',
      );
      try {
        await Future.delayed(backoff);
        if (!_manualStopping) {
          final restarted = await _startMihomoProcess();
          final postOk = restarted &&
              await _platform.onAfterCoreStarted(
                currentMode,
                mixedPort: effectiveMixedPort,
              );
          if (postOk) {
            debugPrint(
              'Mihomo успешно перезапущен ($_restartAttempts/${_restartPolicy.maxAttempts})',
            );
            return;
          }
        }
      } finally {
        _isRestartingCore = false;
      }
    }
    debugPrint("Mihomo завершился неожиданно (code=$code)");
    await stop();
    onUnexpectedStop?.call();
  }

  Future<String?> getCoreVersion() async {
    if (_platform.isCoreRunning) {
      try {
        final res = await http
            .get(Uri.parse('$_controllerBaseUrl/version'))
            .timeout(const Duration(seconds: 2));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map && data['version'] != null) {
            final ver = data['version'].toString().trim();
            if (ver.isNotEmpty) {
              _cachedCoreVersion = ver;
              return ver;
            }
          }
        }
      } catch (_) {}
    }
    if (_cachedCoreVersion != null) return _cachedCoreVersion;
    try {
      final axisPath = await _axisPath;
      final mihomoPath = await _platform.resolveMihomoBinaryPath(axisPath);
      if (mihomoPath == null) return null;
      final res = await Process.run(mihomoPath, ['-v'])
          .timeout(const Duration(seconds: 3));
      final out = '${res.stdout}\n${res.stderr}'.trim();
      final match = RegExp(r'(v\d+\.\d+\.\d+[^\s]*)').firstMatch(out);
      final ver = match?.group(1) ?? (out.isNotEmpty ? out.split('\n').first.trim() : null);
      if (ver != null && ver.isNotEmpty) {
        _cachedCoreVersion = ver;
      }
      return _cachedCoreVersion;
    } catch (_) {
      return null;
    }
  }

  Future<void> _killMihomoProcesses() => _platform.stopCoreProcess();


  Future<bool> _generateMihomoConfig() async {
    final path = await _axisPath;
    final configFile = File(p.join(path, 'config.yaml'));
    await _loadSubscriptions();

    final useTun = _platform.supportsProxyModes && currentMode == modeTun;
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
      final combinedRules = _applyWindowsSplitTunnelRules(
        [...customRules, ...parsed.rules],
        fallbackProxyTarget: _inferYamlProxyTarget(parsed.rules),
      );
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
      final baseRules = hasMatch ? normalizedCustom : [...normalizedCustom, 'MATCH,PROXY'];
      final combined = _applyWindowsSplitTunnelRules(
        baseRules,
        fallbackProxyTarget: 'PROXY',
      );
      rulesSection = combined.map((r) => '  - $r').join('\n');
    }

    final normalizedMode = _normalizeRoutingMode(settings.routingMode);
    final normalizedLogLevel = normalizeLogLevel(settings.logLevel);
    final mixedPort = effectiveMixedPort;
    final String configContent = '''
mixed-port: $mixedPort
allow-lan: ${settings.allowLan}
mode: $normalizedMode
log-level: $normalizedLogLevel
ipv6: ${settings.ipv6}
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
      out['mixed-port'] = effectiveMixedPort;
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

  String _inferYamlProxyTarget(List<String> rules) {
    if (_selectorSelections.isNotEmpty) {
      return _selectorSelections.keys.first;
    }
    for (final rule in rules.reversed) {
      final parts = rule.split(',');
      if (parts.length >= 2 && parts.first.trim().toUpperCase() == 'MATCH') {
        final target = parts.last.trim();
        if (target.isNotEmpty && target.toUpperCase() != 'DIRECT' && target.toUpperCase() != 'REJECT') {
          return target;
        }
      }
    }
    return 'PROXY';
  }

  List<String> _applyWindowsSplitTunnelRules(
    List<String> rules, {
    required String fallbackProxyTarget,
  }) {
    if (!_platform.supportsProxyModes) return rules;
    final items = settings.splitTunnelItems
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (settings.splitTunnelMode == 'off' || items.isEmpty) {
      return rules;
    }

    if (settings.splitTunnelMode == 'bypass') {
      final bypassRules = items.map((exe) => 'PROCESS-NAME,$exe,DIRECT');
      return [...bypassRules, ...rules];
    }

    if (settings.splitTunnelMode == 'only') {
      final onlyRules = items.map((exe) => 'PROCESS-NAME,$exe,$fallbackProxyTarget');
      final withoutMatch = rules
          .where((r) => !r.trim().toUpperCase().startsWith('MATCH,'))
          .toList();
      return [...onlyRules, ...withoutMatch, 'MATCH,DIRECT'];
    }

    return rules;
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
        uploadBytes: (sub['uploadBytes'] as num?)?.toInt(),
        downloadBytes: (sub['downloadBytes'] as num?)?.toInt(),
        totalBytes: (sub['totalBytes'] as num?)?.toInt(),
        expireTimestamp: (sub['expireTimestamp'] as num?)?.toInt(),
        lastUpdatedAt: (sub['lastUpdatedAt'] as num?)?.toInt(),
      );
    }).toList();
  }

  Map<String, int> _parseSubscriptionUserInfo(http.Response response) {
    final header = response.headers['subscription-userinfo'] ?? '';
    if (header.trim().isEmpty) return const {};
    final result = <String, int>{};
    for (final part in header.split(';')) {
      final kv = part.split('=');
      if (kv.length != 2) continue;
      final key = kv[0].trim().toLowerCase();
      final val = int.tryParse(kv[1].trim());
      if (val != null) result[key] = val;
    }
    return result;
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
      final userInfo = _parseSubscriptionUserInfo(fetched.response);
      _subscriptions.add({
        'id': id,
        'name': derivedName,
        'url': url,
        'format': fetched.parsed.format,
        if (fetched.parsed.rawYaml != null) 'rawYaml': fetched.parsed.rawYaml,
        'servers': fetched.parsed.servers,
        if (userInfo.containsKey('upload')) 'uploadBytes': userInfo['upload'],
        if (userInfo.containsKey('download')) 'downloadBytes': userInfo['download'],
        if (userInfo.containsKey('total')) 'totalBytes': userInfo['total'],
        if (userInfo.containsKey('expire')) 'expireTimestamp': userInfo['expire'],
        'lastUpdatedAt': DateTime.now().millisecondsSinceEpoch,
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

  Future<SubscriptionUpdateResult> importLocalYamlProfile({
    required String name,
    required String yamlContent,
  }) async {
    final parsed = YamlProfileService.parse(yamlContent);
    if (parsed == null) {
      return const SubscriptionUpdateResult(success: false);
    }
    await _loadSubscriptions();
    final trimmedName = name.trim();
    final id = 'local_${DateTime.now().millisecondsSinceEpoch}';
    final displayName = trimmedName.isNotEmpty ? trimmedName : 'Local YAML';
    final record = <String, dynamic>{
      'id': id,
      'name': displayName,
      'url': '',
      'format': 'yaml',
      'rawYaml': parsed.rawYaml,
      'servers': parsed.servers,
      'extensionScript': '',
      'extensionScriptEnabled': true,
      'lastUpdatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    _subscriptions.add(record);
    await _saveSubscriptions();
    await getServerEntries();
    return SubscriptionUpdateResult(
      success: true,
      subscriptionId: id,
      subscriptionName: displayName,
      serverCount: parsed.servers.length,
    );
  }

  Future<bool> openDataFolder() async {
    final dir = await AppPaths.dataDir();
    return _platform.openDataFolder(dir.path);
  }

  Future<String?> pickYamlFile() => _platform.pickYamlFile();

  bool get supportsOpenDataFolder => _platform.supportsOpenDataFolder;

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
      final userInfo = _parseSubscriptionUserInfo(fetched.response);
      if (userInfo.containsKey('upload')) sub['uploadBytes'] = userInfo['upload'];
      if (userInfo.containsKey('download')) sub['downloadBytes'] = userInfo['download'];
      if (userInfo.containsKey('total')) sub['totalBytes'] = userInfo['total'];
      if (userInfo.containsKey('expire')) sub['expireTimestamp'] = userInfo['expire'];
      sub['lastUpdatedAt'] = DateTime.now().millisecondsSinceEpoch;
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

  Future<void> setAutoStart(bool enabled) => _platform.setAutoStart(enabled);

  Future<bool> isRunningAsAdmin() => _platform.isRunningAsAdmin();

  Future<bool> relaunchAsAdmin() async {
    if (!Platform.isWindows) return true;
    final isAdmin = await isRunningAsAdmin();
    if (isAdmin) return true;
    try {
      final exePath = Platform.resolvedExecutable;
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
      final result = await Process.run('ping', _platform.pingArgs(host));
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
      client.findProxy = (uri) => "PROXY 127.0.0.1:$effectiveMixedPort";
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

  Stream<({int up, int down})> trafficStream() async* {
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse('$_controllerBaseUrl/traffic'))
          .timeout(const Duration(seconds: 3));
      final response = await request.close();
      await for (final line in response
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map<String, dynamic>) {
            final up = (decoded['up'] as num?)?.toInt() ?? 0;
            final down = (decoded['down'] as num?)?.toInt() ?? 0;
            yield (up: up, down: down);
          }
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Stream<MihomoConnectionsSnapshot> connectionsStream() async* {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect('ws://127.0.0.1:9090/connections')
          .timeout(const Duration(seconds: 3));
      await for (final event in ws) {
        if (event is! String) continue;
        try {
          final decoded = jsonDecode(event);
          if (decoded is! Map<String, dynamic>) continue;
          final downTotal = (decoded['downloadTotal'] as num?)?.toInt() ?? 0;
          final upTotal = (decoded['uploadTotal'] as num?)?.toInt() ?? 0;
          final rawConns = decoded['connections'];
          final conns = <MihomoConnectionInfo>[];
          if (rawConns is List) {
            for (final item in rawConns) {
              if (item is! Map) continue;
              final meta = item['metadata'] is Map ? item['metadata'] as Map : const {};
              final host = (meta['host'] ?? '').toString().trim();
              final destIp = (meta['destinationIP'] ?? '').toString().trim();
              final port = (meta['destinationPort'] ?? '').toString().trim();
              final chainsRaw = item['chains'];
              final chains = chainsRaw is List
                  ? chainsRaw.map((e) => e.toString()).toList()
                  : const <String>[];
              final rule = (item['rule'] ?? '').toString().trim();
              final payload = (item['rulePayload'] ?? '').toString().trim();
              conns.add(MihomoConnectionInfo(
                id: (item['id'] ?? '').toString(),
                host: host.isNotEmpty ? host : destIp,
                port: port,
                network: (meta['network'] ?? '').toString().toUpperCase(),
                process: (meta['process'] ?? '').toString().trim(),
                chains: chains,
                rule: payload.isNotEmpty ? '$rule($payload)' : rule,
                upload: (item['upload'] as num?)?.toInt() ?? 0,
                download: (item['download'] as num?)?.toInt() ?? 0,
              ));
            }
          }
          yield MihomoConnectionsSnapshot(
            downloadTotal: downTotal,
            uploadTotal: upTotal,
            connections: conns,
          );
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      await ws?.close();
    }
  }

  Stream<MihomoLogEntry> logsStream({String level = 'info'}) async* {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect('ws://127.0.0.1:9090/logs?level=$level')
          .timeout(const Duration(seconds: 3));
      await for (final event in ws) {
        if (event is! String) continue;
        try {
          final decoded = jsonDecode(event);
          if (decoded is! Map<String, dynamic>) continue;
          final msg = (decoded['payload'] ?? '').toString().trim();
          if (msg.isEmpty) continue;
          yield MihomoLogEntry(
            level: (decoded['type'] ?? 'info').toString().toLowerCase(),
            message: msg,
            time: DateTime.now(),
          );
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      await ws?.close();
    }
  }

  Future<bool> closeAllConnections() async {
    try {
      final res = await http
          .delete(Uri.parse('$_controllerBaseUrl/connections'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> closeConnection(String id) async {
    if (id.isEmpty) return false;
    try {
      final res = await http
          .delete(Uri.parse('$_controllerBaseUrl/connections/$id'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _waitForProxyReady({Duration timeout = const Duration(seconds: 60)}) async {
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < timeout) {
      if (!_platform.isCoreRunning) return false;
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          effectiveMixedPort,
          timeout: const Duration(milliseconds: 200),
        );
        socket.destroy();
        return true;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 150));
      }
    }
    return false;
  }

  Future<void> cleanupStaleSystemProxy() => _platform.cleanupStaleProxy(
        () => _waitForProxyReady(timeout: const Duration(milliseconds: 250)),
        mixedPort: effectiveMixedPort,
      );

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

  static const List<String> supportedLogLevels = [
    'silent',
    'error',
    'warning',
    'info',
    'debug',
  ];

  static String normalizeLogLevel(String? level) {
    final lower = (level ?? '').trim().toLowerCase();
    if (supportedLogLevels.contains(lower)) return lower;
    return 'info';
  }

  static String normalizeRoutingMode(String? mode) {
    final lower = (mode ?? '').trim().toLowerCase();
    if (lower == 'global' || lower == 'direct' || lower == 'rule') {
      return lower;
    }
    return 'rule';
  }

  String _normalizeRoutingMode(String? mode) => normalizeRoutingMode(mode);

  Future<bool> patchRuntimeConfig(Map<String, dynamic> patch) async {
    if (!isRunning) return true;
    try {
      final res = await http
          .patch(
            Uri.parse('$_controllerBaseUrl/configs'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(patch),
          )
          .timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('patchRuntimeConfig failed: $e');
      return false;
    }
  }

  Future<bool> setRoutingMode(String mode) async {
    final normalized = normalizeRoutingMode(mode);
    settings = settings.copyWith(routingMode: normalized);
    return patchRuntimeConfig({'mode': normalized});
  }

  Future<List<String>> getLocalLanIps() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final ips = <String>{};
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address.trim();
          if (ip.isEmpty ||
              ip.startsWith('127.') ||
              ip.startsWith('169.254.')) {
            continue;
          }
          ips.add(ip);
        }
      }
      return ips.toList()..sort();
    } catch (e) {
      debugPrint('getLocalLanIps failed: $e');
      return const [];
    }
  }

  Future<bool> reloadCoreConfig() async {
    final generated = await _generateMihomoConfig();
    if (!generated) return false;
    if (!isRunning) return true;
    try {
      final path = await _axisPath;
      final configPath = p.join(path, 'config.yaml');
      final res = await http
          .put(
            Uri.parse('$_controllerBaseUrl/configs?force=true'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'path': configPath}),
          )
          .timeout(const Duration(seconds: 5));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('reloadCoreConfig failed: $e');
      return false;
    }
  }

  Future<bool> flushFakeIpCache() async {
    if (!isRunning) return false;
    try {
      final res = await http
          .post(Uri.parse('$_controllerBaseUrl/cache/fakeip/flush'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('flushFakeIpCache failed: $e');
      return false;
    }
  }

  Future<Map<String, int?>> testSelectorGroupDelays(
    MihomoSelectorGroup group,
    String pingMode,
  ) async {
    const builtIns = {'DIRECT', 'REJECT', 'COMPATIBLE', 'PASS'};
    final candidates = group.all
        .where((n) => !builtIns.contains(n.trim().toUpperCase()))
        .toList();
    final results = <String, int?>{};
    final yamlEndpoints = isRunning ? null : _extractYamlProxyEndpoints();
    const batchSize = 6;
    for (var i = 0; i < candidates.length; i += batchSize) {
      final batch = candidates.skip(i).take(batchSize).toList();
      final entries = await Future.wait(
        batch.map((node) async {
          final ms = isRunning
              ? await testProxyDelay(node)
              : await pingServer(
                  node,
                  pingMode,
                  yamlEndpoints: yamlEndpoints,
                );
          return MapEntry(node, ms);
        }),
      );
      for (final entry in entries) {
        results[entry.key] = entry.value;
      }
    }
    return results;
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
