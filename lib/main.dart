import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:system_tray/system_tray.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:country_flags/country_flags.dart';
import 'localization.dart';
import 'core_service.dart';
import 'backup_service.dart';
import 'app_paths.dart';
import 'updater_service.dart';
import 'platform/axis_platform.dart';
import 'theme/m3_theme.dart';
import 'theme/m3_tokens.dart';
import 'services/auto_failover_service.dart';
import 'services/dns_presets.dart';
import 'services/latency_history_service.dart';
import 'services/link_import_service.dart';
import 'services/routing_rules_service.dart';
import 'services/server_export_service.dart';
import 'services/server_name_parser.dart';
import 'services/server_selection_service.dart';
import 'services/subscription_health_service.dart';
import 'services/subscription_sort_service.dart';
import 'widgets/axis_expressive.dart';
import 'widgets/diagnostics_dialog.dart';
import 'widgets/live_monitor_dialog.dart';
import 'widgets/ping_health_strip.dart';
import 'widgets/routing_rules_dialog.dart';
import 'widgets/traffic_sparkline.dart';

bool _cliStartMinimized = false;

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows && args.any(AppPaths.isPortableArg)) {
    AppPaths.portable = true;
  }
  if (Platform.isWindows) {
    _cliStartMinimized = args.any((a) {
      final lower = a.trim().toLowerCase();
      return lower == '-minimized' || lower == '--minimized';
    });
  }
  runApp(const AxisApp());
}

class _TrafficSnapshot {
  final int up;
  final int down;
  final int sessionUp;
  final int sessionDown;
  final List<int> downSamples;
  final List<int> upSamples;

  const _TrafficSnapshot({
    this.up = 0,
    this.down = 0,
    this.sessionUp = 0,
    this.sessionDown = 0,
    this.downSamples = const [],
    this.upSamples = const [],
  });
}

class AxisApp extends StatefulWidget {
  const AxisApp({super.key});
  @override
  State<AxisApp> createState() => _AxisAppState();
}

class _AxisAppState extends State<AxisApp> {
  Color _seedColor = Colors.blue;
  Color? _systemAccentColor;
  bool _useSystemAccent = false;
  String _language = 'ru';
  String _proxyMode = AxisPlatform.instance.supportsProxyModes
      ? CoreService.modeTun
      : CoreService.modeProxy;
  String? _selectedServer;
  String _pingMode = 'tcp';
  String _subscriptionName = '';
  bool _customDnsEnabled = false;
  String _dnsPrimary = '1.1.1.1';
  String _dnsSecondary = '8.8.8.8';
  bool _autoConnect = false;
  bool _startMinimized = false;
  bool _autoCheckUpdates = true;
  int _subAutoUpdateHours = 12;
  String _themeMode = 'system';

  bool _blurIpEnabled = true;

  bool _isLoading = true;
  bool _showFirstRunWizard = false;
  final CoreService _wizardCoreService = CoreService();
  List<String> _favorites = [];
  String _routingRules = '';
  String _routingMode = 'rule';
  bool _allowLan = false;
  bool _ipv6 = false;
  int _mixedPort = 2080;
  String _logLevel = 'info';
  String _splitTunnelMode = 'off';
  List<String> _splitTunnelItems = [];
  String? _activeSubscriptionId;
  Map<String, String> _selectorSelections = {};
  int _configReloadVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadFullConfig();
  }

  Future<File> _getConfigFile() async {
    // Директория данных выбирается централизованно (обычная %LOCALAPPDATA%\Axis
    // или, при запуске с -portable, папка рядом с программой).
    return AppPaths.file('config.json');
  }

  Future<void> _loadSystemAccentColor() async {
    _systemAccentColor = await AxisPlatform.instance.getSystemAccentColor();
  }

  Future<void> _loadFullConfig() async {
    await _loadSystemAccentColor();
    try {
      final file = await _getConfigFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isEmpty) {
          setState(() => _showFirstRunWizard = true);
          return;
        }
        final data = jsonDecode(content);
        setState(() {
          final loadedLang = data['language'] as String?;
          if (loadedLang == 'ru' || loadedLang == 'en' || loadedLang == 'zh') {
            _language = loadedLang!;
          } else {
            _language = (data['isRussian'] ?? true) ? 'ru' : 'en';
          }
          _seedColor = Color(data['seedColor'] ?? Colors.blue.toARGB32());
          _proxyMode = AxisPlatform.instance.supportsProxyModes
              ? (data['proxyMode'] ?? CoreService.modeTun)
              : CoreService.modeProxy;
          _selectedServer = data['selectedServer'];
          _pingMode = data['pingMode'] ?? 'tcp';
          _subscriptionName = data['subscriptionName'] ?? '';
          _customDnsEnabled = data['customDnsEnabled'] ?? false;
          _dnsPrimary = data['dnsPrimary'] ?? '1.1.1.1';
          _dnsSecondary = data['dnsSecondary'] ?? '8.8.8.8';
          _autoConnect = data['autoConnect'] ?? false;
          _startMinimized = data['startMinimized'] ?? false;
          _autoCheckUpdates = data['autoCheckUpdates'] ?? true;
          _subAutoUpdateHours =
              (data['subAutoUpdateHours'] as num?)?.toInt() ?? 12;
          _themeMode = data['themeMode'] ?? 'system';
          _useSystemAccent =
              _systemAccentColor != null && (data['useSystemAccent'] ?? false);
          _blurIpEnabled = data['blurIpEnabled'] ?? true;
          _favorites = List<String>.from(data['favorites'] ?? []);
          _routingRules = data['routingRules'] ?? '';
          _routingMode = CoreService.normalizeRoutingMode(
            data['routingMode']?.toString(),
          );
          _allowLan = data['allowLan'] == true;
          _ipv6 = data['ipv6'] == true;
          final rawPort = (data['mixedPort'] as num?)?.toInt() ?? 2080;
          _mixedPort = (rawPort >= 1024 && rawPort <= 65535) ? rawPort : 2080;
          _logLevel = CoreService.normalizeLogLevel(data['logLevel']?.toString());
          _splitTunnelMode = (data['splitTunnelMode'] ?? 'off').toString();
          _splitTunnelItems = List<String>.from(data['splitTunnelItems'] ?? []);
          _activeSubscriptionId = data['activeSubscriptionId'];
          final rawSelectors = data['selectorSelections'];
          if (rawSelectors is Map) {
            _selectorSelections = rawSelectors.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            );
          }
          _showFirstRunWizard = false;
          _configReloadVersion++;
        });
      } else {
        setState(() => _showFirstRunWizard = true);
      }
    } catch (e) {
      debugPrint("Load error: $e");
      setState(() => _showFirstRunWizard = true);
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveFullConfig() async {
    try {
      final file = await _getConfigFile();
      final data = {
        'language': _language,
        'isRussian': _language == 'ru',
        'seedColor': _seedColor.toARGB32(),
        'proxyMode': _proxyMode,
        'selectedServer': _selectedServer,
        'pingMode': _pingMode,
        'subscriptionName': _subscriptionName,
        'customDnsEnabled': _customDnsEnabled,
        'dnsPrimary': _dnsPrimary,
        'dnsSecondary': _dnsSecondary,
        'autoConnect': _autoConnect,
        'startMinimized': _startMinimized,
        'autoCheckUpdates': _autoCheckUpdates,
        'subAutoUpdateHours': _subAutoUpdateHours,
        'themeMode': _themeMode,
        'useSystemAccent': _useSystemAccent,
        'blurIpEnabled': _blurIpEnabled,
        'favorites': _favorites,
        'routingRules': _routingRules,
        'routingMode': _routingMode,
        'allowLan': _allowLan,
        'ipv6': _ipv6,
        'mixedPort': _mixedPort,
        'logLevel': _logLevel,
        'splitTunnelMode': _splitTunnelMode,
        'splitTunnelItems': _splitTunnelItems,
        'activeSubscriptionId': _activeSubscriptionId,
        'selectorSelections': _selectorSelections,
      };
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint("Save error: $e");
    }
  }

  final Map<int, ThemeData> _themeCache = {};

  ThemeData _appTheme(Color seedColor, Brightness brightness) {
    final key = seedColor.toARGB32() ^ (brightness.index << 1);
    return _themeCache.putIfAbsent(
      key,
      () => buildAxisM3Theme(seedColor, brightness),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: _appTheme(_seedColor, Brightness.light),
        darkTheme: _appTheme(_seedColor, Brightness.dark),
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    final brightness = switch (_themeMode) {
      'light' => Brightness.light,
      'dark' => Brightness.dark,
      _ => View.of(context).platformDispatcher.platformBrightness,
    };

    final activeSeed = (_useSystemAccent && _systemAccentColor != null)
        ? _systemAccentColor!
        : _seedColor;

    if (_showFirstRunWizard) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: _appTheme(activeSeed, brightness),
        home: AxisFirstRunWizard(
          initialLanguage: _language,
          initialThemeMode: _themeMode,
          initialSeedColor: _seedColor,
          initialUseSystemAccent: _useSystemAccent,
          hasSystemAccent: _systemAccentColor != null,
          onLanguageChanged: (lang) => setState(() => _language = lang),
          onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
          onAccentChanged: (color, useSystem) => setState(() {
            _seedColor = color;
            _useSystemAccent = useSystem && _systemAccentColor != null;
          }),
          onImportSubscription: (url, name) =>
              _wizardCoreService.addSubscription(url: url, customName: name),
          onFinish: (imported) async {
            if (imported != null && imported.success) {
              _subscriptionName = imported.subscriptionName ?? _subscriptionName;
              if (imported.subscriptionId != null) {
                _activeSubscriptionId = imported.subscriptionId;
              }
            }
            await _saveFullConfig();
            if (!mounted) return;
            setState(() => _showFirstRunWizard = false);
          },
          onBackupRestored: _loadFullConfig,
        ),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: _appTheme(activeSeed, brightness),
      home: MainNavigation(
        config: {
          'language': _language,
          'isRussian': _language == 'ru',
          'seedColor': _seedColor,
          'proxyMode': _proxyMode,
          'selectedServer': _selectedServer,
          'pingMode': _pingMode,
          'subscriptionName': _subscriptionName,
          'customDnsEnabled': _customDnsEnabled,
          'dnsPrimary': _dnsPrimary,
          'dnsSecondary': _dnsSecondary,
          'autoConnect': _autoConnect,
          'startMinimized': _startMinimized,
          'autoCheckUpdates': _autoCheckUpdates,
          'subAutoUpdateHours': _subAutoUpdateHours,
          'themeMode': _themeMode,
          'useSystemAccent': _useSystemAccent,
          'hasSystemAccent': _systemAccentColor != null,
          'blurIpEnabled': _blurIpEnabled,
          'favorites': _favorites,
          'routingRules': _routingRules,
          'routingMode': _routingMode,
          'allowLan': _allowLan,
          'ipv6': _ipv6,
          'mixedPort': _mixedPort,
          'logLevel': _logLevel,
          'splitTunnelMode': _splitTunnelMode,
          'splitTunnelItems': _splitTunnelItems,
          'activeSubscriptionId': _activeSubscriptionId,
          'selectorSelections': _selectorSelections,
          'configVersion': _configReloadVersion,
        },
        onConfigChange: (newConfig) {
          setState(() {
            _language =
                newConfig['language'] ??
                (newConfig['isRussian'] == true ? 'ru' : _language);
            _seedColor = newConfig['seedColor'] ?? _seedColor;
            _proxyMode = newConfig['proxyMode'] ?? _proxyMode;
            _selectedServer = newConfig['selectedServer'];
            _pingMode = newConfig['pingMode'] ?? _pingMode;
            _subscriptionName =
                newConfig['subscriptionName'] ?? _subscriptionName;
            _customDnsEnabled =
                newConfig['customDnsEnabled'] ?? _customDnsEnabled;
            _dnsPrimary = newConfig['dnsPrimary'] ?? _dnsPrimary;
            _dnsSecondary = newConfig['dnsSecondary'] ?? _dnsSecondary;
            _autoConnect = newConfig['autoConnect'] ?? _autoConnect;
            _startMinimized = newConfig['startMinimized'] ?? _startMinimized;
            _autoCheckUpdates =
                newConfig['autoCheckUpdates'] ?? _autoCheckUpdates;
            _subAutoUpdateHours =
                (newConfig['subAutoUpdateHours'] as num?)?.toInt() ??
                _subAutoUpdateHours;
            _themeMode = newConfig['themeMode'] ?? _themeMode;
            if (newConfig.containsKey('useSystemAccent')) {
              _useSystemAccent =
                  _systemAccentColor != null &&
                  (newConfig['useSystemAccent'] == true);
            }
            _blurIpEnabled = newConfig['blurIpEnabled'] ?? _blurIpEnabled;
            _favorites = List<String>.from(
              newConfig['favorites'] ?? _favorites,
            );
            _routingRules = newConfig['routingRules'] ?? _routingRules;
            if (newConfig.containsKey('routingMode')) {
              _routingMode = CoreService.normalizeRoutingMode(
                newConfig['routingMode']?.toString(),
              );
            }
            if (newConfig.containsKey('allowLan')) {
              _allowLan = newConfig['allowLan'] == true;
            }
            if (newConfig.containsKey('ipv6')) {
              _ipv6 = newConfig['ipv6'] == true;
            }
            if (newConfig.containsKey('mixedPort')) {
              final rawPort = (newConfig['mixedPort'] as num?)?.toInt();
              if (rawPort != null && rawPort >= 1024 && rawPort <= 65535) {
                _mixedPort = rawPort;
              }
            }
            if (newConfig.containsKey('logLevel')) {
              _logLevel = CoreService.normalizeLogLevel(
                newConfig['logLevel']?.toString(),
              );
            }
            _splitTunnelMode =
                (newConfig['splitTunnelMode'] ?? _splitTunnelMode).toString();
            if (newConfig['splitTunnelItems'] is List) {
              _splitTunnelItems = List<String>.from(
                newConfig['splitTunnelItems'] as List,
              );
            }
            _activeSubscriptionId = newConfig['activeSubscriptionId'];
            if (newConfig['selectorSelections'] is Map) {
              _selectorSelections = Map<String, String>.from(
                newConfig['selectorSelections'] as Map,
              );
            }
          });
          _saveFullConfig();
        },
        onColorChange: (c) {
          setState(() => _seedColor = c);
          _saveFullConfig();
        },
        onReloadConfig: _loadFullConfig,
      ),
    );
  }
}

class CustomExpansionTile extends StatefulWidget {
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final List<Widget> children;
  final bool initiallyExpanded;
  final Color? backgroundColor;
  final Color? collapsedBackgroundColor;
  final EdgeInsetsGeometry tilePadding;
  final EdgeInsetsGeometry childrenPadding;

  const CustomExpansionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.children,
    this.initiallyExpanded = false,
    this.backgroundColor,
    this.collapsedBackgroundColor,
    this.tilePadding = const EdgeInsets.symmetric(horizontal: 16),
    this.childrenPadding = const EdgeInsets.fromLTRB(8, 0, 8, 8),
  });

  @override
  State<CustomExpansionTile> createState() => _CustomExpansionTileState();
}

class _CustomExpansionTileState extends State<CustomExpansionTile>
    with SingleTickerProviderStateMixin {
  late bool _expanded;
  late AnimationController _controller;
  late Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _controller = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _rotationAnimation = Tween<double>(
      begin: 0,
      end: 0.5,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    if (_expanded) _controller.value = 1.0;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: widget.tilePadding,
          title: widget.title,
          subtitle: widget.subtitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.trailing != null) widget.trailing!,
              RotationTransition(
                turns: _rotationAnimation,
                child: Icon(Icons.expand_more, color: cs.onSurfaceVariant),
              ),
            ],
          ),
          onTap: _toggle,
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: widget.childrenPadding,
            child: Column(children: widget.children),
          ),
          crossFadeState: _expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
          sizeCurve: Curves.easeInOut,
        ),
      ],
    );
  }
}

class MainNavigation extends StatefulWidget {
  final Map<String, dynamic> config;
  final Function(Map<String, dynamic>) onConfigChange;
  final Function(Color) onColorChange;
  final Future<void> Function() onReloadConfig;

  const MainNavigation({
    super.key,
    required this.config,
    required this.onConfigChange,
    required this.onColorChange,
    required this.onReloadConfig,
  });

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation>
    with WidgetsBindingObserver {
  final ValueNotifier<int> _selectedIndexNotifier = ValueNotifier<int>(0);
  void _selectTab(int index) => _selectedIndexNotifier.value = index;
  bool _isConnected = false;
  bool _isConnecting = false;
  IpInfo _ipInfo = const IpInfo('...', null);
  int _ipFetchEpoch = 0;
  String? _selectedServer;

  String _pingMode = 'tcp';
  String _subscriptionName = '';
  Timer? _updateTimer;
  Timer? _uptimeTimer;
  static const int _maxTrafficSamples = 30;
  StreamSubscription<({int up, int down})>? _trafficSub;
  final List<int> _downSamples = [];
  final List<int> _upSamples = [];
  int _sessionDownBytes = 0;
  int _sessionUpBytes = 0;
  final ValueNotifier<String> _uptimeNotifier = ValueNotifier<String>('00:00');
  final ValueNotifier<_TrafficSnapshot> _trafficNotifier =
      ValueNotifier<_TrafficSnapshot>(const _TrafficSnapshot());

  void _resetTrafficStats() {
    _downSamples.clear();
    _upSamples.clear();
    _sessionDownBytes = 0;
    _sessionUpBytes = 0;
    _trafficNotifier.value = const _TrafficSnapshot();
  }
  DateTime? _connectedSince;
  bool _isPingingAll = false;
  bool _isPingingSingle = false;
  bool _isSelectingFastest = false;
  bool _isAutoFailoverRunning = false;
  bool _isSyncingAllSubs = false;
  SubscriptionSortMode _subscriptionSortMode = SubscriptionSortMode.updated;
  final TextEditingController _profileSearchController = TextEditingController();
  bool _sortByPing = false;
  bool _showFavoritesOnly = false;
  PingHealthFilter _pingHealthFilter = PingHealthFilter.all;
  String? _selectedProtocolFilter;
  final LatencyHistoryTracker _latencyTracker = LatencyHistoryTracker();
  final ValueNotifier<bool> _ipHoveredNotifier = ValueNotifier<bool>(false);
  final TextEditingController _proxySearchController = TextEditingController();
  final ValueNotifier<String> _proxySearchNotifier = ValueNotifier<String>('');
  static final String? _monoFontFamily = GoogleFonts.robotoMono().fontFamily;
  late final Future<PackageInfo> _packageInfoFuture =
      PackageInfo.fromPlatform();
  late final Future<String?> _coreVersionFuture = _coreService.getCoreVersion();
  Map<String, int?> _pingByServer = {};
  VoidCallback? _settingsPageRefresh;
  bool _autoUpdateRunning = false;
  late Future<List<SubscriptionGroup>> _subscriptionsFuture;
  late Future<List<ServerEntry>> _customServersFuture;
  late Future<List<MihomoSelectorGroup>> _selectorsFuture;

  void _reloadServersData() {
    _subscriptionsFuture = _coreService.getSubscriptionGroups();
    _customServersFuture = _coreService.getServerEntries();
    _selectorsFuture = _coreService.getSelectors();
  }

  final CoreService _coreService = CoreService();
  final AxisPlatform _platform = AxisPlatform.instance;
  late final SystemTray _systemTray = SystemTray();
  late final AppWindow _appWindow = AppWindow();
  final TextEditingController _dnsPrimaryController = TextEditingController();
  final TextEditingController _dnsSecondaryController = TextEditingController();
  final TextEditingController _mixedPortController = TextEditingController();
  Future<List<String>> _lanIpsFuture = Future.value(const <String>[]);

  String get _currentLang =>
      (widget.config['language'] as String?) ??
      (widget.config['isRussian'] == true ? 'ru' : 'en');

  AxisStrings get s => AxisStrings.of(_currentLang);

  void _emitConfigChange(Map<String, dynamic> config) {
    widget.onConfigChange(config);
    _settingsPageRefresh?.call();
  }

  @override
  void didUpdateWidget(covariant MainNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldLang =
        (oldWidget.config['language'] as String?) ??
        (oldWidget.config['isRussian'] == true ? 'ru' : 'en');
    if (oldLang != _currentLang && _platform.supportsSystemTray) {
      unawaited(_updateTrayMenu());
    }
    final oldHours = (oldWidget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12;
    final newHours = (widget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12;
    if (oldHours != newHours) {
      _startAutoUpdateTask();
    }
    if (oldWidget.config['configVersion'] != widget.config['configVersion']) {
      _syncFromWidgetConfig();
      _startAutoUpdateTask();
      _reloadServersData();
      if (_platform.supportsSystemTray) {
        unawaited(_updateTrayMenu());
      }
    }
  }

  CoreSettings _buildCoreSettings({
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
    final rawPort = mixedPort ?? ((widget.config['mixedPort'] as num?)?.toInt() ?? 2080);
    final safePort = (rawPort >= 1024 && rawPort <= 65535) ? rawPort : 2080;
    return CoreSettings(
      tunEnabled: tunEnabled ?? (widget.config['tunEnabled'] ?? false),
      customDnsEnabled:
          customDnsEnabled ?? (widget.config['customDnsEnabled'] ?? false),
      dnsPrimary: dnsPrimary ?? (widget.config['dnsPrimary'] ?? '1.1.1.1'),
      dnsSecondary:
          dnsSecondary ?? (widget.config['dnsSecondary'] ?? '8.8.8.8'),
      routingRules: routingRules ?? (widget.config['routingRules'] ?? ''),
      routingMode: CoreService.normalizeRoutingMode(
        routingMode ?? widget.config['routingMode']?.toString(),
      ),
      allowLan: allowLan ?? (widget.config['allowLan'] == true),
      ipv6: ipv6 ?? (widget.config['ipv6'] == true),
      mixedPort: safePort,
      logLevel: CoreService.normalizeLogLevel(
        logLevel ?? widget.config['logLevel']?.toString(),
      ),
      splitTunnelMode:
          splitTunnelMode ??
          (widget.config['splitTunnelMode'] ?? 'off').toString(),
      splitTunnelItems:
          splitTunnelItems ??
          List<String>.from(widget.config['splitTunnelItems'] ?? const []),
    );
  }

  String _routingModeLabel(String mode) => switch (
    CoreService.normalizeRoutingMode(mode)
  ) {
    'global' => s.routingModeGlobal,
    'direct' => s.routingModeDirect,
    _ => s.routingModeRule,
  };

  Future<void> _switchRoutingMode(String mode) async {
    final normalized = CoreService.normalizeRoutingMode(mode);
    final current = CoreService.normalizeRoutingMode(
      widget.config['routingMode']?.toString(),
    );
    if (normalized == current) return;
    _emitConfigChange({...widget.config, 'routingMode': normalized});
    _coreService.applySettings(_buildCoreSettings(routingMode: normalized));
    final ok = await _coreService.setRoutingMode(normalized);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.routingModeSwitchFailed)),
      );
    }
    _settingsPageRefresh?.call();
  }

  void _syncFromWidgetConfig() {
    _coreService.currentMode = _platform.supportsProxyModes
        ? (widget.config['proxyMode'] ?? CoreService.modeTun)
        : CoreService.modeProxy;
    _selectedServer = widget.config['selectedServer'];
    _pingMode = widget.config['pingMode'] ?? 'tcp';
    _subscriptionName = widget.config['subscriptionName'] ?? '';
    final nextPrimary = widget.config['dnsPrimary'] ?? '1.1.1.1';
    if (_dnsPrimaryController.text != nextPrimary) {
      _dnsPrimaryController.text = nextPrimary;
    }
    final nextSecondary = widget.config['dnsSecondary'] ?? '8.8.8.8';
    if (_dnsSecondaryController.text != nextSecondary) {
      _dnsSecondaryController.text = nextSecondary;
    }
    final nextPort = ((widget.config['mixedPort'] as num?)?.toInt() ?? 2080)
        .toString();
    if (_mixedPortController.text != nextPort) {
      _mixedPortController.text = nextPort;
    }
    _coreService.applySettings(_buildCoreSettings());
    _coreService.applyActiveSubscriptionId(
      widget.config['activeSubscriptionId'] as String?,
    );
    final rawSelections = widget.config['selectorSelections'];
    if (rawSelections is Map) {
      _coreService.applySelectorSelections(
        rawSelections.map((k, v) => MapEntry(k.toString(), v.toString())),
      );
    }
  }

  bool _lanIpsLoaded = false;

  void _ensureLanIpsLoaded() {
    if (_lanIpsLoaded) return;
    _lanIpsLoaded = true;
    _lanIpsFuture = _coreService.getLocalLanIps();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _coreService.onUnexpectedStop = _handleUnexpectedDisconnect;
    _syncFromWidgetConfig();
    if (widget.config['allowLan'] == true) {
      _ensureLanIpsLoaded();
    }
    _reloadServersData();
    _startAutoUpdateTask();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeBackgroundServices();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _coreService.onUnexpectedStop = null;
    _updateTimer?.cancel();
    _startupSubUpdateTimer?.cancel();
    _uptimeTimer?.cancel();
    _trafficSub?.cancel();
    _uptimeNotifier.dispose();
    _trafficNotifier.dispose();
    _ipHoveredNotifier.dispose();
    _selectedIndexNotifier.dispose();
    _proxySearchController.dispose();
    _profileSearchController.dispose();
    _proxySearchNotifier.dispose();
    _dnsPrimaryController.dispose();
    _dnsSecondaryController.dispose();
    _mixedPortController.dispose();
    super.dispose();
  }

  Future<void> _initializeBackgroundServices() async {
    try {
      await _coreService.cleanupStaleSystemProxy();
    } catch (e) {
      debugPrint('Stale proxy cleanup failed: $e');
    }
    try {
      await _restoreSelectedServer();
    } catch (e) {
      debugPrint('Restore selected server failed: $e');
    }
    if (_platform.supportsSystemTray) {
      try {
        await _initSystemTray();
      } catch (e) {
        debugPrint('System tray init failed: $e');
      }
      if (widget.config['startMinimized'] == true || _cliStartMinimized) {
        await _hideWindowToTray();
      }
    }
    if (mounted && !_isConnected && await _coreService.isVpnOrCoreAlive()) {
      await _restoreConnectedState();
    }
    if (widget.config['autoConnect'] == true && mounted && !_isConnected) {
      final isTun =
          _platform.supportsProxyModes &&
          _coreService.currentMode == CoreService.modeTun;
      final canAutoConnect = !isTun ||
          await _coreService.isServiceAvailable() ||
          await _coreService.isRunningAsAdmin();
      if (canAutoConnect && mounted && !_isConnected) {
        await _handleConnect();
      }
    }
    if (_platform.supportsSelfUpdate &&
        widget.config['autoCheckUpdates'] != false &&
        mounted) {
      unawaited(_checkForUpdates(silent: true));
    }
  }

  bool _isCheckingUpdates = false;

  Future<void> _checkForUpdates({bool silent = false}) async {
    if (!_platform.supportsSelfUpdate || _isCheckingUpdates) return;
    final ongoing = UpdaterService.activeDownload.value;
    if (ongoing != null && ongoing.isRunning) {
      await _showUpdateDialog(ongoing.info);
      return;
    }
    if (mounted) {
      setState(() => _isCheckingUpdates = true);
    }
    try {
      final result = await UpdaterService.checkForUpdates();
      if (!mounted) return;
      if (result.hasUpdate && result.info != null) {
        await _showUpdateDialog(result.info!);
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.error != null ? '${s.updateFailed}: ${result.error}' : s.upToDate,
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdates = false);
      }
    }
  }

  Future<void> _showUpdateDialog(AppUpdateInfo info) async {
    if (!mounted) return;
    String? statusMsg;
    bool statusIsError = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return ValueListenableBuilder<UpdateDownloadState?>(
              valueListenable: UpdaterService.activeDownload,
              builder: (context, dlState, _) {
                final isUpdating = dlState?.isRunning == true;
                final progress = dlState?.progress ?? 0.0;
                final stageText = dlState?.stage == 'installing'
                    ? s.updateInstalling
                    : s.updateDownloading;
                return AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: MdShape.extraLargeRadius,
                  ),
                  title: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: MdShape.mediumRadius,
                        ),
                        child: Icon(
                          Icons.system_update_rounded,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.updateAvailable,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'v${info.currentVersion} → v${info.latestVersion}',
                              style: textTheme.labelMedium?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  content: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: SizedBox(
                      width: double.maxFinite,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (info.releaseNotes.isNotEmpty && !isUpdating)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 220),
                              child: Container(
                                padding: const EdgeInsets.all(MdSpacing.sm),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHigh,
                                  borderRadius: MdShape.mediumRadius,
                                ),
                                child: SingleChildScrollView(
                                  child: Text(
                                    info.releaseNotes,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (isUpdating) ...[
                            Text(
                              stageText,
                              style: textTheme.bodyMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: MdSpacing.sm),
                            AxisWavyLinearProgressIndicator(
                              value: progress,
                              height: 14,
                            ),
                          ],
                          if (statusMsg != null) ...[
                            const SizedBox(height: MdSpacing.sm),
                            Text(
                              statusMsg!,
                              style: textTheme.bodySmall?.copyWith(
                                color: statusIsError ? cs.error : cs.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(isUpdating ? s.updateMinimize : s.updateLater),
                    ),
                    FilledButton.icon(
                      onPressed: isUpdating
                          ? null
                          : () async {
                              if (info.downloadUrl == null) {
                                await launchUrl(Uri.parse(info.releaseUrl));
                                if (ctx.mounted) Navigator.pop(ctx);
                                return;
                              }
                              setDialogState(() {
                                statusMsg = null;
                                statusIsError = false;
                              });
                              final res =
                                  await UpdaterService.downloadAndApplyUpdate(
                                info,
                                onProgress: (_, _) {},
                                beforeExit: () => _coreService.stop(),
                                androidNotifTitle:
                                    '${s.updateNotifDownloading} v${info.latestVersion}',
                                androidReadyTitle: s.updateNotifReadyTitle,
                                androidReadyBody: s.updateNotifReadyBody,
                              );
                              if (!dialogCtx.mounted) return;
                              if (res == UpdateApplyStatus.started &&
                                  Platform.isAndroid) {
                                Navigator.pop(dialogCtx);
                              } else if (res ==
                                  UpdateApplyStatus.permissionRequired) {
                                setDialogState(() {
                                  statusMsg = s.updateInstallPermissionHint;
                                  statusIsError = false;
                                });
                              } else if (res == UpdateApplyStatus.failed) {
                                setDialogState(() {
                                  statusMsg = s.updateFailed;
                                  statusIsError = true;
                                });
                              }
                            },
                      icon: isUpdating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              info.downloadUrl != null
                                  ? Icons.download_rounded
                                  : Icons.open_in_new_rounded,
                              size: 18,
                            ),
                      label: Text(s.updateDownloadInstall),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_isConnecting) {
      unawaited(_syncVpnStateOnResume());
      unawaited(_runDueSubscriptionUpdates());
    }
  }

  Future<void> _syncVpnStateOnResume() async {
    final alive = await _coreService.isVpnOrCoreAlive();
    if (!mounted) return;
    if (_isConnected && !alive) {
      await _coreService.stop();
      _handleUnexpectedDisconnect();
    } else if (!_isConnected && alive) {
      await _restoreConnectedState();
    }
  }

  Future<void> _restoreConnectedState() async {
    final since = await _coreService.getConnectedSince();
    if (!mounted || _isConnected) return;
    _activateConnectedUi(since ?? DateTime.now());
    unawaited(_updateTrayMenu());
  }

  void _activateConnectedUi(DateTime since) {
    _connectedSince = since;
    _uptimeNotifier.value = _formatUptime();
    _uptimeTimer?.cancel();
    _uptimeTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isConnected) {
        _uptimeNotifier.value = _formatUptime();
      }
    });
    _resetTrafficStats();
    _trafficSub?.cancel();
    _trafficSub = _coreService.trafficStream().listen((t) {
      if (mounted && _isConnected) {
        _downSamples.add(t.down);
        _upSamples.add(t.up);
        if (_downSamples.length > _maxTrafficSamples) {
          _downSamples.removeAt(0);
        }
        if (_upSamples.length > _maxTrafficSamples) {
          _upSamples.removeAt(0);
        }
        _sessionDownBytes += t.down;
        _sessionUpBytes += t.up;
        _trafficNotifier.value = _TrafficSnapshot(
          up: t.up,
          down: t.down,
          sessionUp: _sessionUpBytes,
          sessionDown: _sessionDownBytes,
          downSamples: List<int>.unmodifiable(_downSamples),
          upSamples: List<int>.unmodifiable(_upSamples),
        );
      }
    });
    setState(() {
      _isConnecting = false;
      _isConnected = true;
      _ipInfo = const IpInfo('...', null);
    });
    unawaited(_refreshPublicIp(attempts: 6));
  }

  void _handleUnexpectedDisconnect() {
    if (!mounted || !_isConnected) return;
    _uptimeTimer?.cancel();
    _uptimeTimer = null;
    _trafficSub?.cancel();
    _trafficSub = null;
    _resetTrafficStats();
    _uptimeNotifier.value = '00:00';
    _ipFetchEpoch++;
    setState(() {
      _isConnecting = false;
      _isConnected = false;
      _connectedSince = null;
      _ipInfo = IpInfo(s.disconnected, null);
    });
    unawaited(_updateTrayMenu());
  }

  Future<void> _initSystemTray() async {
    if (!_platform.supportsSystemTray) return;
    try {
      final iconPath = _trayIconPath('assets/tray_disconnected.ico');
      if (iconPath == null) return;
      await _systemTray.initSystemTray(title: 'Axis VPN', iconPath: iconPath);
      await _updateTrayMenu();
      _systemTray.registerSystemTrayEventHandler((name) {
        if (name == kSystemTrayEventClick) {
          _appWindow.show();
        } else if (name == kSystemTrayEventRightClick) {
          _systemTray.popUpContextMenu();
        }
      });
    } catch (e) {
      debugPrint('Tray error: $e');
    }
  }

  String? _trayIconPath(String assetPath) {
    if (assetPath.isEmpty || !_platform.supportsSystemTray) return null;
    return p.join(
      p.dirname(Platform.resolvedExecutable),
      'data',
      'flutter_assets',
      assetPath,
    );
  }

  Future<void> _updateTrayIcon() async {
    if (!_platform.supportsSystemTray) return;
    final connectedIcon = _trayIconPath('assets/tray_connected.ico');
    final disconnectedIcon = _trayIconPath('assets/tray_disconnected.ico');
    if (connectedIcon == null || disconnectedIcon == null) return;
    await _systemTray.setImage(_isConnected ? connectedIcon : disconnectedIcon);
  }

  Future<void> _updateTrayMenu() async {
    if (!_platform.supportsSystemTray) return;
    try {
      final routingMode = CoreService.normalizeRoutingMode(
        widget.config['routingMode']?.toString(),
      );
      final serverLabel = _selectedServer != null
          ? _displayServerNameFromRaw(_selectedServer!)
          : '';
      final tooltip = _isConnected
          ? (serverLabel.isNotEmpty
                ? 'Axis — $serverLabel'
                : 'Axis — ${s.vpnActive}')
          : 'Axis — ${s.disconnected}';

      final Menu menu = Menu();
      await menu.buildFrom([
        MenuItemLabel(
          label: _isConnected ? s.disconnect : s.connect,
          onClicked: (_) => _handleConnect(),
        ),
        MenuSeparator(),
        SubMenu(
          label: s.routingMode,
          children: [
            MenuItemCheckbox(
              label: s.routingModeRule,
              checked: routingMode == 'rule',
              onClicked: (_) => unawaited(_switchRoutingMode('rule')),
            ),
            MenuItemCheckbox(
              label: s.routingModeGlobal,
              checked: routingMode == 'global',
              onClicked: (_) => unawaited(_switchRoutingMode('global')),
            ),
            MenuItemCheckbox(
              label: s.routingModeDirect,
              checked: routingMode == 'direct',
              onClicked: (_) => unawaited(_switchRoutingMode('direct')),
            ),
          ],
        ),
        if (_platform.supportsProxyModes)
          SubMenu(
            label: s.proxyMode,
            children: [
              MenuItemCheckbox(
                label: s.tunMode,
                checked: _coreService.currentMode == CoreService.modeTun,
                onClicked: (_) => unawaited(_switchProxyMode(CoreService.modeTun)),
              ),
              MenuItemCheckbox(
                label: s.sysProxy,
                checked: _coreService.currentMode == CoreService.modeSysProxy,
                onClicked: (_) =>
                    unawaited(_switchProxyMode(CoreService.modeSysProxy)),
              ),
              MenuItemCheckbox(
                label: s.simpleProxy,
                checked: _coreService.currentMode == CoreService.modeProxy,
                onClicked: (_) =>
                    unawaited(_switchProxyMode(CoreService.modeProxy)),
              ),
            ],
          ),
        MenuItemLabel(
          label: s.fastestServer,
          onClicked: (_) => unawaited(_selectFastestServer()),
        ),
        MenuItemLabel(
          label: s.flushDnsCache,
          enabled: _isConnected,
          onClicked: (_) => unawaited(_coreService.flushFakeIpCache()),
        ),
        MenuSeparator(),
        MenuItemLabel(label: s.showWindow, onClicked: (_) => _appWindow.show()),
        MenuItemLabel(
          label: s.exit,
          onClicked: (_) async {
            await _coreService.stop();
            exit(0);
          },
        ),
      ]);
      await _systemTray.setContextMenu(menu);
      await _systemTray.setToolTip(tooltip);
      await _updateTrayIcon();
    } catch (e) {
      debugPrint('Tray menu update error: $e');
    }
  }

  Future<void> _hideWindowToTray() async {
    if (!_platform.supportsWindowControls) return;
    try {
      await _appWindow.hide();
    } catch (e) {
      debugPrint('Hide to tray error: $e');
    }
  }

  Timer? _startupSubUpdateTimer;

  void _startAutoUpdateTask() {
    _updateTimer?.cancel();
    _updateTimer = null;
    _startupSubUpdateTimer?.cancel();
    _startupSubUpdateTimer = null;
    final intervalHours =
        (widget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12;
    if (intervalHours <= 0) return;

    _startupSubUpdateTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) unawaited(_runDueSubscriptionUpdates());
    });
    _updateTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (mounted) unawaited(_runDueSubscriptionUpdates());
    });
  }

  Future<void> _runDueSubscriptionUpdates() async {
    final intervalHours =
        (widget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12;
    if (intervalHours <= 0 || _autoUpdateRunning) return;
    _autoUpdateRunning = true;
    var updatedAny = false;
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final thresholdMs = intervalHours * Duration.millisecondsPerHour;
      final groups = await _coreService.getSubscriptionGroups();
      for (final group in groups) {
        if (!group.url.startsWith('http')) continue;
        final lastMs = group.lastUpdatedAt;
        if (lastMs != null && (nowMs - lastMs) < thresholdMs) continue;
        try {
          final res = await _coreService.refreshSubscription(group.id);
          if (res.success) updatedAny = true;
        } catch (e) {
          debugPrint('Auto-update failed for ${group.name}: $e');
        }
      }
    } finally {
      _autoUpdateRunning = false;
    }
    if (updatedAny && mounted) {
      setState(() => _reloadServersData());
    }
  }

  String _formatLastUpdated(int epochMs) {
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(epochMs),
    );
    if (diff.inMinutes < 1) return '${s.subUpdatedPrefix} ${s.subUpdatedJustNow}';
    if (diff.inHours < 1) return '${s.subUpdatedPrefix} ${diff.inMinutes}m';
    if (diff.inDays < 1) return '${s.subUpdatedPrefix} ${diff.inHours}${s.subHoursShort}';
    return '${s.subUpdatedPrefix} ${diff.inDays}d';
  }

  Future<void> _restoreSelectedServer() async {
    final saved = _selectedServer;
    if (saved == null || saved.isEmpty) return;
    final servers = await _coreService.getServers();
    if (!mounted || servers.isEmpty) return;
    if (servers.contains(saved)) {
      await _coreService.selectServer(saved);
      if (!mounted) return;
      setState(() => _selectedServer = saved);
      return;
    }
    final fallback = servers.first;
    await _coreService.selectServer(fallback);
    if (!mounted) return;
    setState(() => _selectedServer = fallback);
    _emitConfigChange({...widget.config, 'selectedServer': fallback});
  }

  Future<void> _pingAllServers() async {
    setState(() => _isPingingAll = true);
    final results = await _coreService.pingAllServers(_pingMode);
    if (!mounted) return;
    setState(() {
      _pingByServer = results;
      _latencyTracker.recordAll(results);
      _isPingingAll = false;
    });
  }

  Future<void> _pingSelectedServer() async {
    final target = _selectedServer;
    if (target == null || _isPingingSingle) return;
    setState(() => _isPingingSingle = true);
    final ms = await _coreService.pingServer(target, _pingMode);
    if (!mounted) return;
    setState(() {
      _pingByServer[target] = ms;
      _latencyTracker.record(target, ms);
      _isPingingSingle = false;
    });
    if (_isConnected && (ms == null || ms <= 0)) {
      unawaited(_tryAutoFailover(target));
    }
  }

  Future<void> _tryAutoFailover(String failedServer) async {
    if (_isAutoFailoverRunning ||
        !mounted ||
        !_isConnected ||
        _selectedServer != failedServer) {
      return;
    }
    _isAutoFailoverRunning = true;
    try {
      final selectors = await _coreService.getSelectors();
      if (!mounted || !_isConnected || _selectedServer != failedServer) return;
      final primaryGroup = selectors.cast<MihomoSelectorGroup?>().firstWhere(
        (g) => g != null && g.isSelectable,
        orElse: () => null,
      );

      final List<String> candidates;
      if (primaryGroup != null) {
        candidates = primaryGroup.all
            .where(ServerSelectionService.isSelectableNode)
            .toList();
      } else {
        final entries = await _coreService.getServerEntries();
        if (!mounted || !_isConnected || _selectedServer != failedServer) return;
        candidates = entries.map((e) => e.name).toList();
      }

      final sampleHistory = <String, List<int?>>{};
      for (final name in candidates) {
        final samples = _latencyTracker.samplesFor(name);
        if (samples.isNotEmpty) {
          sampleHistory[name] = samples;
        } else if (_pingByServer[name] != null) {
          sampleHistory[name] = [_pingByServer[name]];
        }
      }

      final backup = AutoFailoverService.pickBackupServer(
        currentServer: failedServer,
        candidates: candidates,
        sampleHistory: sampleHistory,
      );
      if (backup == null ||
          !mounted ||
          !_isConnected ||
          _selectedServer != failedServer) {
        return;
      }

      if (primaryGroup != null) {
        await _selectInSelector(primaryGroup, backup);
      } else {
        final ok = await _coreService.selectServer(backup);
        if (!mounted || !ok) return;
        setState(() => _selectedServer = backup);
        _emitConfigChange({...widget.config, 'selectedServer': backup});
        if (_isConnected) {
          unawaited(_coreService.updateActiveServer(backup));
          unawaited(_updateTrayMenu());
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${s.fastestServerSelected}: ${_displayServerNameFromRaw(backup)}',
          ),
        ),
      );
    } finally {
      _isAutoFailoverRunning = false;
    }
  }

  Future<void> _selectFastestServer() async {
    if (_isSelectingFastest) return;
    setState(() => _isSelectingFastest = true);
    try {
      final selectors = await _coreService.getSelectors();
      final primaryGroup = selectors.cast<MihomoSelectorGroup?>().firstWhere(
        (g) => g != null && g.isSelectable,
        orElse: () => null,
      );

      final List<String> candidates;
      if (primaryGroup != null) {
        candidates = primaryGroup.all
            .where(ServerSelectionService.isSelectableNode)
            .toList();
      } else {
        final entries = await _coreService.getServerEntries();
        candidates = entries.map((e) => e.name).toList();
      }

      if (candidates.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.noReachableServers)),
        );
        return;
      }

      var best = ServerSelectionService.pickFastestServer(
        candidates,
        _pingByServer,
      );
      if (best == null) {
        final delays = primaryGroup != null
            ? await _coreService.testSelectorGroupDelays(
                primaryGroup,
                _pingMode,
              )
            : await _coreService.pingAllServers(_pingMode);
        if (!mounted) return;
        setState(() {
          _pingByServer = {..._pingByServer, ...delays};
          _latencyTracker.recordAll(delays);
        });
        best = ServerSelectionService.pickFastestServer(
          candidates,
          _pingByServer,
        );
      }

      if (!mounted) return;
      if (best == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.noReachableServers)),
        );
        return;
      }

      final bestMs = _pingByServer[best];
      if (primaryGroup != null) {
        await _selectInSelector(primaryGroup, best);
      } else {
        final ok = await _coreService.selectServer(best);
        if (!mounted || !ok) return;
        setState(() => _selectedServer = best);
        _emitConfigChange({...widget.config, 'selectedServer': best});
        if (_isConnected) {
          unawaited(_coreService.updateActiveServer(best));
          unawaited(_refreshPublicIp(previousIp: _ipInfo.ip, attempts: 6));
        }
      }
      if (!mounted) return;
      final label = _displayServerNameFromRaw(best);
      final msg = bestMs != null && bestMs > 0
          ? '${s.fastestServerSelected}: $label ($bestMs ms)'
          : '${s.fastestServerSelected}: $label';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _isSelectingFastest = false);
    }
  }

  Future<void> _showQuickServerSheet() async {
    final selectors = await _coreService.getSelectors();
    if (!mounted) return;
    final primaryGroup = selectors.isNotEmpty ? selectors.first : null;
    final nodes = primaryGroup?.all ?? <String>[];
    if (nodes.isEmpty) {
      _selectTab(1);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final maxH = MediaQuery.sizeOf(ctx).height * 0.62;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _decodeDisplayName(primaryGroup!.name),
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_subscriptionName.isNotEmpty)
                            Text(
                              _subscriptionName,
                              style: textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isSelectingFastest
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              unawaited(_selectFastestServer());
                            },
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: Text(s.fastestServer),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _selectTab(1);
                      },
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(s.proxiesLabel),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  itemCount: nodes.length,
                  itemBuilder: (_, index) {
                    final node = nodes[index];
                    final selected = node == _selectedServer;
                    final pingMs = _pingByServer[node];
                    final cc = _displayCountryCodeFromRaw(node);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        color: selected
                            ? cs.secondaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: selected
                                  ? cs.surface.withValues(alpha: 0.45)
                                  : cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: _hasSupportedFlag(cc)
                                ? _countryFlag(cc!, width: 22, height: 16)
                                : Icon(
                                    Icons.public_rounded,
                                    size: 18,
                                    color: cs.onSurfaceVariant,
                                  ),
                          ),
                          title: Text(
                            _displayServerNameFromRaw(node),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected
                                  ? cs.onSecondaryContainer
                                  : cs.onSurface,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (pingMs != null)
                                Text(
                                  '$pingMs ms',
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: pingMs < 150
                                        ? Colors.green
                                        : (pingMs < 350
                                            ? Colors.orange
                                            : cs.error),
                                  ),
                                ),
                              if (selected) ...[
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 20,
                                  color: cs.primary,
                                ),
                              ],
                            ],
                          ),
                          onTap: () async {
                            Navigator.pop(ctx);
                            if (node == _selectedServer) return;
                            await _coreService.selectInSelector(
                              primaryGroup.name,
                              node,
                            );
                            if (!mounted) return;
                            setState(() => _selectedServer = node);
                            _emitConfigChange({
                              ...widget.config,
                              'selectedServer': node,
                            });
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _displayServerName(ServerEntry entry) {
    return _decodeDisplayName(entry.name);
  }

  String _displayServerNameFromRaw(String raw) =>
      ServerNameParser.stripCountryPrefix(raw);

  String _decodeDisplayName(String value) =>
      ServerNameParser.decodeDisplayName(value);

  String? _displayCountryCodeFromRaw(String raw) =>
      ServerNameParser.extractCountryCode(raw);

  String _proxyTypeFromLink(String link) {
    final trimmed = link.trim();
    final scheme = trimmed.split('://').first.toLowerCase();
    if (scheme.isEmpty) return 'Unknown';
    if (scheme == 'vmess') return 'VMess';
    if (scheme == 'vless') return 'VLESS';
    if (scheme == 'ss') return 'Shadowsocks';
    if (scheme == 'trojan') return 'Trojan';
    if (scheme == 'http') return 'HTTP';
    if (scheme == 'socks') return 'SOCKS';
    return scheme.toUpperCase();
  }

  Future<void> _showAddServerDialog() async {
    final nameCtrl = TextEditingController();
    final linkCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final detected = LinkImportService.extractServerLinks(linkCtrl.text);
          final isBulk = detected.length > 1;
          return AlertDialog(
            title: Text(s.addServer),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!isBulk) ...[
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(labelText: s.name),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: linkCtrl,
                      minLines: 2,
                      maxLines: 5,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: s.serverLink,
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: s.wizardPaste,
                              icon: const Icon(Icons.content_paste_rounded),
                              onPressed: () async {
                                final data = await Clipboard.getData(
                                  Clipboard.kTextPlain,
                                );
                                final text = data?.text ?? '';
                                if (text.isNotEmpty) {
                                  linkCtrl.text = text;
                                  linkCtrl.selection = TextSelection.collapsed(
                                    offset: text.length,
                                  );
                                  setDialogState(() {});
                                }
                              },
                            ),
                            ?_qrScanSuffixIcon(linkCtrl),
                          ],
                        ),
                      ),
                    ),
                    if (isBulk) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(
                            Icons.playlist_add_check_rounded,
                            size: 16,
                          ),
                          label: Text(
                            '${detected.length} ${s.linksDetectedSuffix}',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: () async {
                  final links = LinkImportService.extractServerLinks(
                    linkCtrl.text,
                  );
                  if (links.length > 1) {
                    var added = 0;
                    for (final item in links) {
                      final ok = await _coreService.addCustomServer(
                        name: item.name,
                        link: item.link,
                      );
                      if (ok) added++;
                    }
                    if (!ctx.mounted || !mounted) return;
                    Navigator.of(ctx).pop();
                    if (added == 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.serverAddFailed)),
                      );
                      return;
                    }
                    setState(() => _reloadServersData());
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('${s.serversImported}: $added'),
                      ),
                    );
                    return;
                  }
                  final ok = await _coreService.addCustomServer(
                    name: nameCtrl.text.trim(),
                    link: linkCtrl.text.trim(),
                  );
                  if (!ctx.mounted || !mounted) return;
                  Navigator.of(ctx).pop();
                  if (!ok) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(s.serverAddFailed)));
                    return;
                  }
                  setState(() => _reloadServersData());
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.serverAdded)));
                },
                child: Text(s.add),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    linkCtrl.dispose();
  }

  Future<void> _showImportYamlProfileDialog() async {
    final nameCtrl = TextEditingController();
    final yamlCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
        title: Text(s.importYamlProfile),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: s.subscriptionName),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: yamlCtrl,
                  minLines: 6,
                  maxLines: 10,
                  style: TextStyle(fontFamily: _monoFontFamily, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: s.yamlContentHint,
                    border: const OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      if (_coreService.supportsOpenDataFolder)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final content = await _coreService.pickYamlFile();
                            if (content != null && content.trim().isNotEmpty) {
                              yamlCtrl.text = content;
                            }
                          },
                          icon: const Icon(Icons.folder_open_rounded, size: 18),
                          label: Text(s.pickYamlFileBtn),
                        ),
                      TextButton.icon(
                        onPressed: () async {
                          final data = await Clipboard.getData(
                            Clipboard.kTextPlain,
                          );
                          final text = data?.text ?? '';
                          if (text.isNotEmpty) yamlCtrl.text = text;
                        },
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: Text(s.wizardPaste),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final result = await _coreService.importLocalYamlProfile(
                name: nameCtrl.text.trim(),
                yamlContent: yamlCtrl.text,
              );
              if (!ctx.mounted || !mounted) return;
              Navigator.pop(ctx);
              if (!result.success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(s.yamlImportFailed)),
                );
                return;
              }
              setState(() => _reloadServersData());
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(s.yamlImportSuccess)),
              );
            },
            child: Text(s.add),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    yamlCtrl.dispose();
  }

  Future<void> _showAddSubscriptionDialog() async {
    final urlCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.addSubscription),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: urlCtrl,
                  decoration: InputDecoration(
                    labelText: s.subUrl,
                    suffixIcon: _qrScanSuffixIcon(urlCtrl),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: s.subscriptionName),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final result = await _coreService.addSubscription(
                url: urlCtrl.text.trim(),
                customName: nameCtrl.text.trim().isEmpty
                    ? null
                    : nameCtrl.text.trim(),
              );
              if (!ctx.mounted || !mounted) return;
              Navigator.of(ctx).pop();
              if (!result.success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(s.subscriptionAddFailed)),
                );
                return;
              }
              setState(() {
                _subscriptionName =
                    result.subscriptionName ?? _subscriptionName;
                _reloadServersData();
              });
              _emitConfigChange({
                ...widget.config,
                'subscriptionName': _subscriptionName,
                if (result.subscriptionId != null)
                  'activeSubscriptionId': result.subscriptionId,
              });
            },
            child: Text(s.add),
          ),
        ],
      ),
    );
  }

  Future<void> _showRenameSubscriptionDialog(SubscriptionGroup group) async {
    final nameCtrl = TextEditingController(text: group.name);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.renameSubscription),
        content: TextField(
          controller: nameCtrl,
          decoration: InputDecoration(labelText: s.subscriptionName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              await _coreService.renameSubscription(
                group.id,
                nameCtrl.text.trim(),
              );
              if (!ctx.mounted || !mounted) return;
              Navigator.of(ctx).pop();
              setState(() => _reloadServersData());
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshSubscription(SubscriptionGroup group) async {
    final result = await _coreService.refreshSubscription(group.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.success ? s.subscriptionSynced : s.subscriptionSyncFailed,
        ),
      ),
    );
    if (result.success) {
      setState(() => _reloadServersData());
    }
  }

  Future<void> _refreshAllSubscriptions(List<SubscriptionGroup> groups) async {
    if (_isSyncingAllSubs || groups.isEmpty) return;
    setState(() => _isSyncingAllSubs = true);
    var okCount = 0;
    try {
      for (final g in groups) {
        final result = await _coreService.refreshSubscription(g.id);
        if (result.success) okCount++;
      }
      if (!mounted) return;
      setState(() => _reloadServersData());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.subsSyncedSummary}: $okCount/${groups.length}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncingAllSubs = false);
    }
  }

  void _showSubscriptionQrDialog(SubscriptionGroup group) {
    final url = group.url.trim();
    if (url.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
        title: Text(group.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: MdShape.largeRadius,
              ),
              child: QrImageView(data: url, size: 200),
            ),
            const SizedBox(height: 12),
            SelectableText(
              url,
              maxLines: 3,
              style: TextStyle(
                fontFamily: _monoFontFamily,
                fontSize: 11.5,
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(s.linkCopied)),
              );
            },
            child: Text(s.copyUrl),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.ok),
          ),
        ],
      ),
    );
  }

  Future<void> _showSubscriptionContextMenu(
    SubscriptionGroup group,
    Offset position,
  ) async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'sync',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.sync_rounded),
            title: Text(s.syncSubscription),
          ),
        ),
        if (group.url.trim().isNotEmpty) ...[
          PopupMenuItem(
            value: 'copy_url',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.copy_rounded),
              title: Text(s.copyUrl),
            ),
          ),
          PopupMenuItem(
            value: 'qr',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.qr_code_rounded),
              title: Text(s.qrCode),
            ),
          ),
        ],
        PopupMenuItem(
          value: 'rename',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.edit),
            title: Text(s.renameSubscription),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(s.deleteSubscription),
          ),
        ),
      ],
    );
    if (!mounted) return;
    if (selected == 'sync') {
      await _refreshSubscription(group);
    } else if (selected == 'copy_url') {
      Clipboard.setData(ClipboardData(text: group.url.trim()));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.linkCopied)),
      );
    } else if (selected == 'qr') {
      _showSubscriptionQrDialog(group);
    } else if (selected == 'rename') {
      await _showRenameSubscriptionDialog(group);
    } else if (selected == 'delete') {
      await _deleteSubscription(group);
    }
  }

  Future<void> _deleteSubscription(SubscriptionGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteSubscription),
        content: Text(group.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.deleteSubscription),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await _coreService.deleteSubscription(group.id);
    if (!mounted) return;
    if (ok) {
      final favorites = List<String>.from(
        widget.config['favorites'] as List<String>? ?? [],
      );
      final removedNames = group.servers.map((e) => e.name).toSet();
      favorites.removeWhere(removedNames.contains);
      if (_selectedServer != null && removedNames.contains(_selectedServer)) {
        _selectedServer = null;
        _ipInfo = IpInfo(s.disconnected, null);
      }
      _emitConfigChange({
        ...widget.config,
        'favorites': favorites,
        'selectedServer': _selectedServer,
      });
      setState(() => _reloadServersData());
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.subscriptionDeleted)));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.subscriptionDeleteFailed)));
    }
  }

  Future<void> _handleResetSettings() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
          title: Text(s.resetSettingsConfirmTitle),
          content: Text(s.resetSettingsConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.resetSettings),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final defaultProxyMode = _platform.supportsProxyModes
        ? CoreService.modeTun
        : CoreService.modeProxy;
    _coreService.currentMode = defaultProxyMode;
    _dnsPrimaryController.text = '1.1.1.1';
    _dnsSecondaryController.text = '8.8.8.8';
    _mixedPortController.text = '2080';
    final nextConfig = <String, dynamic>{
      ...widget.config,
      'proxyMode': defaultProxyMode,
      'tunEnabled': defaultProxyMode == CoreService.modeTun,
      'pingMode': 'tcp',
      'customDnsEnabled': false,
      'dnsPrimary': '1.1.1.1',
      'dnsSecondary': '8.8.8.8',
      'routingMode': 'rule',
      'allowLan': false,
      'ipv6': false,
      'mixedPort': 2080,
      'splitTunnelMode': 'off',
      'splitTunnelItems': <String>[],
      'autoConnect': false,
      'startMinimized': false,
      'autoCheckUpdates': true,
      'subAutoUpdateHours': 12,
      'themeMode': 'system',
      'useSystemAccent': false,
      'blurIpEnabled': true,
    };
    _coreService.applySettings(
      _buildCoreSettings(
        tunEnabled: defaultProxyMode == CoreService.modeTun,
        customDnsEnabled: false,
        dnsPrimary: '1.1.1.1',
        dnsSecondary: '8.8.8.8',
        routingMode: 'rule',
        allowLan: false,
        ipv6: false,
        mixedPort: 2080,
        splitTunnelMode: 'off',
        splitTunnelItems: const [],
      ),
    );
    _emitConfigChange(nextConfig);
    _settingsPageRefresh?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.settingsResetDone)),
    );
  }

  Future<void> _handleExportBackup() async {
    final json = await BackupService.buildBackupJson();
    final saved = await _platform.saveBackupFile(
      suggestedName: BackupService.suggestedFileName(),
      content: json,
    );
    if (!mounted) return;
    if (saved) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.backupExported)));
    }
  }

  Future<void> _handleImportBackup() async {
    final raw = await _platform.pickBackupFile();
    if (raw == null || !mounted) return;
    final preview = BackupService.parseBackup(raw);
    if (preview == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.backupInvalid)));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.backupImportConfirmTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.backupImportConfirmBody),
            const SizedBox(height: 12),
            Text('${s.backupSubsCount}: ${preview.subscriptionsCount}'),
            Text('${s.backupCustomCount}: ${preview.customServersCount}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.backupImportAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_isConnected) {
      await _handleConnect();
    }
    await BackupService.applyBackup(
      preview,
      supportsProxyModes: _platform.supportsProxyModes,
    );
    await widget.onReloadConfig();
    if (!mounted) return;
    _syncFromWidgetConfig();
    _startAutoUpdateTask();
    setState(() => _reloadServersData());
    if (_platform.supportsSystemTray) {
      unawaited(_updateTrayMenu());
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.backupImported)));
  }

  Future<void> _refreshPublicIp({
    String? previousIp,
    int attempts = 5,
  }) async {
    if (!_isConnected) return;
    final epoch = ++_ipFetchEpoch;
    IpInfo? latest;
    final prevTrimmed = previousIp?.trim();
    for (int i = 0; i < attempts; i++) {
      if (!mounted || !_isConnected || epoch != _ipFetchEpoch) return;
      final candidate = await _coreService.fetchPublicIP();
      if (!mounted || !_isConnected || epoch != _ipFetchEpoch) return;
      final candidateIp = candidate.ip.trim();
      final isValid =
          candidateIp.isNotEmpty &&
          candidateIp != '...' &&
          candidateIp != '0.0.0.0';
      if (isValid) {
        latest = candidate;
        if (prevTrimmed == null ||
            prevTrimmed.isEmpty ||
            prevTrimmed == '...' ||
            candidateIp != prevTrimmed) {
          break;
        }
      }
      if (i < attempts - 1) {
        await Future.delayed(const Duration(milliseconds: 450));
      }
    }
    if (!mounted || !_isConnected || epoch != _ipFetchEpoch) return;
    setState(() {
      if (latest != null) {
        _ipInfo = latest;
      }
    });
  }

  bool _isManagingService = false;

  String _serviceStepText(String step) => switch (step) {
    'checking_binary' => s.serviceCheckingBinary,
    'requesting_uac' => s.serviceRequestingUac,
    'starting_service' => s.serviceStarting,
    'ready' => s.serviceReady,
    _ => s.serviceInstalling,
  };

  Future<bool> _installServiceWithDialog() async {
    if (!mounted) return false;
    final progressNotifier = ValueNotifier<double>(0.08);
    final stepNotifier = ValueNotifier<String>(
      _serviceStepText('checking_binary'),
    );

    bool dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: MdShape.extraLargeRadius,
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: MdShape.mediumRadius,
                ),
                child: Icon(
                  Icons.admin_panel_settings_rounded,
                  color: cs.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  s.serviceInstallTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ValueListenableBuilder<String>(
                    valueListenable: stepNotifier,
                    builder: (_, stepText, _) => Text(
                      stepText,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ValueListenableBuilder<double>(
                    valueListenable: progressNotifier,
                    builder: (_, value, _) => AxisWavyLinearProgressIndicator(
                      value: value,
                      height: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ).whenComplete(() => dialogOpen = false);

    final installed = await _coreService.installAndStartService(
      onProgress: (step, progress) {
        stepNotifier.value = _serviceStepText(step);
        progressNotifier.value = progress;
      },
    );

    if (dialogOpen && mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    progressNotifier.dispose();
    stepNotifier.dispose();
    if (mounted) {
      setState(() {});
      _settingsPageRefresh?.call();
    }
    return installed;
  }

  Future<void> _uninstallServiceWithFeedback() async {
    if (_isManagingService) return;
    setState(() => _isManagingService = true);
    _settingsPageRefresh?.call();
    try {
      if (_isConnected && _coreService.currentMode == CoreService.modeTun) {
        await _coreService.stop();
        _uptimeTimer?.cancel();
        _uptimeTimer = null;
        _trafficSub?.cancel();
        _trafficSub = null;
        _resetTrafficStats();
        _uptimeNotifier.value = '00:00';
        if (mounted) {
          setState(() {
            _isConnected = false;
            _connectedSince = null;
            _ipInfo = IpInfo(s.disconnected, null);
          });
          await _updateTrayMenu();
        }
      }
      final removed = await _coreService.uninstallService();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(removed ? s.serviceRemoved : s.serviceRemoveFailed),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isManagingService = false);
        _settingsPageRefresh?.call();
      }
    }
  }

  Future<bool> _ensureTunReady() async {
    if (!_platform.supportsSystemService) return true;
    if (await _coreService.isServiceAvailable()) return true;
    if (await _coreService.isRunningAsAdmin()) return true;
    if (!mounted) return false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: MdShape.extraLargeRadius,
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: MdShape.mediumRadius,
                ),
                child: Icon(
                  Icons.admin_panel_settings_rounded,
                  color: cs.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  s.serviceTunTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          content: Text(s.serviceTunDesc),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.serviceInstallBtn),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return false;

    final installed = await _installServiceWithDialog();
    if (installed) return true;

    if (!mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.adminRightsFailed)));
    return false;
  }

  Future<void> _switchProxyMode(String v) async {
    if (v == _coreService.currentMode) return;
    if (_platform.supportsProxyModes && v == CoreService.modeTun) {
      final tunReady = await _ensureTunReady();
      if (!tunReady) return;
    }
    _coreService.currentMode = v;
    final tunEnabled = v == CoreService.modeTun;
    _coreService.applySettings(
      _buildCoreSettings(
        tunEnabled: tunEnabled,
        dnsPrimary: _dnsPrimaryController.text.trim(),
        dnsSecondary: _dnsSecondaryController.text.trim(),
      ),
    );
    _emitConfigChange({
      ...widget.config,
      'proxyMode': v,
      'tunEnabled': tunEnabled,
    });
    if (_isConnected) {
      await _coreService.stop();
      final started = await _coreService.initAndStart();
      if (!mounted) return;
      if (!started) {
        _uptimeTimer?.cancel();
        _uptimeTimer = null;
        _trafficSub?.cancel();
        _trafficSub = null;
        _resetTrafficStats();
        _uptimeNotifier.value = '00:00';
        _ipFetchEpoch++;
        setState(() {
          _isConnected = false;
          _connectedSince = null;
          _ipInfo = IpInfo(s.disconnected, null);
        });
        await _updateTrayMenu();
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.connectFailed)));
      }
    }
  }

  Future<void> _handleConnect() async {
    if (_isConnecting) return;
    if (_isConnected) {
      setState(() => _isConnecting = true);
      await Future.wait([
        _coreService.stop(),
        Future.delayed(const Duration(milliseconds: 260)),
      ]);
      _uptimeTimer?.cancel();
      _uptimeTimer = null;
      _trafficSub?.cancel();
      _trafficSub = null;
      _resetTrafficStats();
      _uptimeNotifier.value = '00:00';
      _ipFetchEpoch++;
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _isConnected = false;
        _connectedSince = null;
        _ipInfo = IpInfo(s.disconnected, null);
      });
    } else {
      if (_platform.supportsProxyModes &&
          _coreService.currentMode == CoreService.modeTun) {
        final tunReady = await _ensureTunReady();
        if (!tunReady) return;
      }
      if (_selectedServer == null) {
        final selectors = await _coreService.getSelectors();
        if (selectors.isEmpty) {
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(s.noServersAdded)));
          return;
        }
        final firstGroup = selectors.first;
        final initialNode =
            firstGroup.now ??
            (firstGroup.all.isNotEmpty ? firstGroup.all.first : null);
        if (initialNode != null) {
          _selectedServer = initialNode;
          _emitConfigChange({...widget.config, 'selectedServer': initialNode});
        }
      }
      setState(() => _isConnecting = true);
      await _coreService.updateActiveServer(_selectedServer);
      final started = await _coreService.initAndStart();
      if (!started) {
        if (!mounted) return;
        setState(() {
          _isConnecting = false;
          _isConnected = false;
          _ipInfo = IpInfo(s.disconnected, null);
        });
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.connectFailed)));
        return;
      }
      if (!mounted) return;
      _activateConnectedUi(DateTime.now());
    }
    unawaited(_updateTrayMenu());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = this.s;

    return PopScope(
      canPop: !_platform.supportsWindowControls,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || !_platform.supportsWindowControls) return;
        await _hideWindowToTray();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = MdWindowSizeClass.fromWidth(constraints.maxWidth).isCompact;

          final tabPages = [
            _dashboard(cs),
            _servers(cs),
            _profiles(cs),
            _settings(cs),
          ];

          final content = Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: MdWindowSizeClass.maxContentWidth,
              ),
              child: ValueListenableBuilder<int>(
                valueListenable: _selectedIndexNotifier,
                builder: (context, selectedIndex, _) {
                  return AxisSharedAxisTabView(
                    index: selectedIndex,
                    axis: isCompact ? Axis.horizontal : Axis.vertical,
                    children: tabPages,
                  );
                },
              ),
            ),
          );

          final navDestinations = [
            AxisNavDestination(
              icon: Icons.shield_outlined,
              selectedIcon: Icons.shield_rounded,
              label: s.shieldLabel,
              showStatusDot: true,
            ),
            AxisNavDestination(
              icon: Icons.lan_outlined,
              selectedIcon: Icons.lan_rounded,
              label: s.proxiesLabel,
            ),
            AxisNavDestination(
              icon: Icons.folder_outlined,
              selectedIcon: Icons.folder_rounded,
              label: s.profilesLabel,
            ),
            AxisNavDestination(
              icon: Icons.settings_outlined,
              selectedIcon: Icons.settings_rounded,
              label: s.settingsLabel,
            ),
          ];

          return Scaffold(
            extendBody: isCompact,
            backgroundColor: cs.surface,
            bottomNavigationBar: isCompact
                ? ValueListenableBuilder<int>(
                    valueListenable: _selectedIndexNotifier,
                    builder: (context, selectedIndex, _) {
                      return AxisFloatingNavBar(
                        selectedIndex: selectedIndex,
                        onDestinationSelected: _selectTab,
                        destinations: navDestinations,
                        isConnected: _isConnected,
                        isConnecting: _isConnecting,
                      );
                    },
                  )
                : null,
            body: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  top: -90,
                  left: -90,
                  child: IgnorePointer(
                    child: AxisCornerCookie(
                      isConnected: _isConnected,
                      size: 340,
                    ),
                  ),
                ),
                isCompact
                    ? SafeArea(bottom: false, child: content)
                    : SafeArea(
                        child: Row(
                          children: [
                            ValueListenableBuilder<int>(
                              valueListenable: _selectedIndexNotifier,
                              builder: (context, selectedIndex, _) {
                                return AxisFloatingNavRail(
                                  selectedIndex: selectedIndex,
                                  onDestinationSelected: _selectTab,
                                  destinations: navDestinations,
                                  isConnected: _isConnected,
                                  isConnecting: _isConnecting,
                                );
                              },
                            ),
                            Expanded(child: content),
                          ],
                        ),
                      ),
              ],
            ),
          );
        },
      ),
    );
  }

  bool _hasSupportedFlag(String? countryCode) {
    if (countryCode == null) return false;
    final code = countryCode.trim().toUpperCase();
    return code.length == 2 && FlagCode.fromCountryCode(code) != null;
  }

  Widget _countryFlag(
    String countryCode, {
    double width = 22,
    double height = 16,
    double radius = 4,
    Widget? fallback,
  }) {
    final code = countryCode.trim().toUpperCase();
    if (code.length != 2 || FlagCode.fromCountryCode(code) == null) {
      return fallback ?? Icon(Icons.public_rounded, size: height);
    }
    return CountryFlag.fromCountryCode(
      code,
      theme: ImageTheme(
        width: width,
        height: height,
        shape: RoundedRectangle(radius),
      ),
    );
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    final base = (hour >= 5 && hour <= 11)
        ? s.greetingMorning
        : (hour >= 12 && hour <= 16)
            ? s.greetingAfternoon
            : (hour >= 17 && hour <= 22)
                ? s.greetingEvening
                : s.greetingNight;
    final user =
        (Platform.environment['USERNAME'] ?? Platform.environment['USER'] ?? '')
            .trim();
    return user.isNotEmpty ? '$base, $user' : base;
  }

  String _formatUptime() {
    final since = _connectedSince;
    if (since == null) return '00:00';
    final d = DateTime.now().difference(since);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$sec' : '$m:$sec';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }

  String _formatSpeed(int bytesPerSec) => '${_formatBytes(bytesPerSec)}/s';

  String _formatExpireDate(int epochSeconds) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d.$m.${dt.year}';
  }

  Widget _dashboard(ColorScheme cs) {
    final textTheme = Theme.of(context).textTheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    final heroCard = Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: MdShape.extraLargeRadius,
        side: BorderSide(color: cs.outlineVariant, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(isCompact ? 16 : MdSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AxisCoreEmblem(
              isConnected: _isConnected,
              size: isCompact ? 82 : 112,
            ),
            SizedBox(width: isCompact ? 14 : MdSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AxisInfoChip(
                    leading: AxisStatusDot(
                      active: _isConnected,
                      color: _isConnected
                          ? cs.onSecondaryContainer
                          : cs.onSurfaceVariant,
                    ),
                    label: _isConnected ? s.vpnActive : s.vpnInactive,
                    containerColor: _isConnected
                        ? cs.secondaryContainer
                        : cs.surfaceContainerHigh,
                    contentColor: _isConnected
                        ? cs.onSecondaryContainer
                        : cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: MdSpacing.xs + 4),
                  Text(
                    _greetingText(),
                    style: (isCompact
                            ? textTheme.headlineSmall
                            : textTheme.headlineMedium)
                        ?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: MdSpacing.xs + 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (_platform.supportsProxyModes)
                        PopupMenuButton<String>(
                          initialValue: _coreService.currentMode,
                          onSelected: _switchProxyMode,
                          tooltip: s.proxyMode,
                          itemBuilder: (ctx) => [
                            PopupMenuItem(
                              value: CoreService.modeSysProxy,
                              child: Row(
                                children: [
                                  const Icon(Icons.public, size: 18),
                                  const SizedBox(width: 10),
                                  Text(s.sysProxy),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: CoreService.modeProxy,
                              child: Row(
                                children: [
                                  const Icon(Icons.lan_outlined, size: 18),
                                  const SizedBox(width: 10),
                                  Text(s.simpleProxy),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: CoreService.modeTun,
                              child: Row(
                                children: [
                                  const Icon(Icons.vpn_key_outlined, size: 18),
                                  const SizedBox(width: 10),
                                  Text(s.tunMode),
                                ],
                              ),
                            ),
                          ],
                          child: Material(
                            color: cs.surfaceContainerHigh,
                            borderRadius: MdShape.fullRadius,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _coreService.currentMode ==
                                            CoreService.modeTun
                                        ? Icons.vpn_key_outlined
                                        : (_coreService.currentMode ==
                                                  CoreService.modeProxy
                                              ? Icons.lan_outlined
                                              : Icons.public),
                                    size: 15,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    switch (_coreService.currentMode) {
                                      CoreService.modeTun => 'TUN',
                                      CoreService.modeProxy => s.simpleProxy,
                                      _ => s.sysProxy,
                                    },
                                    style: textTheme.labelLarge?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      PopupMenuButton<String>(
                        initialValue: CoreService.normalizeRoutingMode(
                          widget.config['routingMode']?.toString(),
                        ),
                        onSelected: _switchRoutingMode,
                        tooltip: s.routingMode,
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'rule',
                            child: Row(
                              children: [
                                const Icon(Icons.alt_route_rounded, size: 18),
                                const SizedBox(width: 10),
                                Text(s.routingModeRule),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'global',
                            child: Row(
                              children: [
                                const Icon(Icons.language_rounded, size: 18),
                                const SizedBox(width: 10),
                                Text(s.routingModeGlobal),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'direct',
                            child: Row(
                              children: [
                                const Icon(Icons.route_rounded, size: 18),
                                const SizedBox(width: 10),
                                Text(s.routingModeDirect),
                              ],
                            ),
                          ),
                        ],
                        child: Material(
                          color: cs.surfaceContainerHigh,
                          borderRadius: MdShape.fullRadius,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  switch (CoreService.normalizeRoutingMode(
                                    widget.config['routingMode']?.toString(),
                                  )) {
                                    'global' => Icons.language_rounded,
                                    'direct' => Icons.route_rounded,
                                    _ => Icons.alt_route_rounded,
                                  },
                                  size: 15,
                                  color: cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  _routingModeLabel(
                                    widget.config['routingMode']?.toString() ??
                                        'rule',
                                  ),
                                  style: textTheme.labelLarge?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: cs.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final selectedPing =
        _selectedServer != null ? _pingByServer[_selectedServer!] : null;
    final pingColor = selectedPing == null
        ? cs.onSurfaceVariant
        : (selectedPing < 150
              ? Colors.green
              : (selectedPing < 350 ? Colors.orange : cs.error));

    final serverCard = Material(
      color: cs.surfaceContainer,
      borderRadius: MdShape.largeIncreasedRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isCompact ? _showQuickServerSheet : () => _selectTab(1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: MdShape.mediumRadius,
                ),
                alignment: Alignment.center,
                child: (_selectedServer != null &&
                        _hasSupportedFlag(
                          _displayCountryCodeFromRaw(_selectedServer!),
                        ))
                    ? _countryFlag(
                        _displayCountryCodeFromRaw(_selectedServer!)!,
                        width: 26,
                        height: 19,
                        radius: 4,
                      )
                    : Icon(
                        Icons.public,
                        size: 24,
                        color: cs.onSecondaryContainer,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _selectedServer != null
                          ? _displayServerNameFromRaw(_selectedServer!)
                          : s.selectServer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.emphasizedTitleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subscriptionName.isNotEmpty
                          ? _subscriptionName
                          : s.proxiesLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_selectedServer != null) ...[
                const SizedBox(width: 8),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: MdShape.fullRadius,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _isPingingSingle ? null : _pingSelectedServer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: _isPingingSingle
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cs.primary,
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.speed_rounded,
                                  size: 14,
                                  color: pingColor,
                                ),
                                if (selectedPing != null) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    '$selectedPing ms',
                                    style: textTheme.labelMedium?.copyWith(
                                      color: pingColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                isCompact
                    ? Icons.unfold_more_rounded
                    : Icons.chevron_right_rounded,
                size: 22,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );

    final subscriptionCard = FutureBuilder<List<SubscriptionGroup>>(
      future: _subscriptionsFuture,
      builder: (context, snap) {
        final groups = snap.data ?? const <SubscriptionGroup>[];
        final activeId = widget.config['activeSubscriptionId'] as String?;
        SubscriptionGroup? group;
        if (groups.isNotEmpty) {
          group = groups.firstWhere(
            (g) => g.id == activeId,
            orElse: () => groups.first,
          );
        }
        final total = group?.totalBytes ?? 0;
        final used = group?.usedBytes ?? 0;
        final hasTrafficQuota = total > 0;
        final ratio = hasTrafficQuota ? (used / total).clamp(0.0, 1.0) : 0.0;
        final expire = group?.expireTimestamp;
        final expireText = (expire != null && expire > 0)
            ? _formatExpireDate(expire)
            : null;
        final subtitleText = hasTrafficQuota
            ? '${_formatBytes(used)} / ${_formatBytes(total)}'
            : (group != null
                  ? '${group.servers.length} • ${group.name}'
                  : s.noServersHint);

        return Material(
          color: cs.surfaceContainerLow,
          borderRadius: MdShape.largeIncreasedRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _selectTab(2),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                borderRadius: MdShape.largeIncreasedRadius,
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: cs.tertiaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.data_usage_rounded,
                          size: 18,
                          color: cs.onTertiaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group?.name ?? s.profilesLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              subtitleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (expireText != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHigh,
                            borderRadius: MdShape.fullRadius,
                          ),
                          child: Text(
                            expireText,
                            style: textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (hasTrafficQuota) ...[
                    const SizedBox(height: 12),
                    _isConnected
                        ? AxisWavyLinearProgressIndicator(
                            value: ratio,
                            height: 10,
                          )
                        : ClipRRect(
                            borderRadius: MdShape.fullRadius,
                            child: LinearProgressIndicator(
                              value: ratio,
                              minHeight: 6,
                              backgroundColor: cs.surfaceContainerHighest,
                            ),
                          ),
                  ],
                  if (group != null)
                    Builder(
                      builder: (_) {
                        final health = SubscriptionHealthService.evaluate(group!);
                        if (!health.needsAttention) {
                          return const SizedBox.shrink();
                        }
                        final isCritical =
                            health.level == SubscriptionHealthLevel.critical;
                        final bg = isCritical
                            ? cs.errorContainer
                            : cs.tertiaryContainer;
                        final fg = isCritical
                            ? cs.onErrorContainer
                            : cs.onTertiaryContainer;
                        final message = health.isExpired
                            ? s.subExpired
                            : (health.isTrafficExhausted
                                  ? s.quotaExhausted
                                  : ((health.daysLeft != null &&
                                            health.daysLeft! <= 3)
                                        ? '${s.subExpiringSoon} (${health.daysLeft}d)'
                                        : s.quotaLowWarning));
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: MdShape.fullRadius,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isCritical
                                        ? Icons.error_outline_rounded
                                        : Icons.warning_amber_rounded,
                                    size: 14,
                                    color: fg,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    message,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: fg,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );

    final statsRow = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: MdShape.largeIncreasedRadius,
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: ValueListenableBuilder<_TrafficSnapshot>(
                valueListenable: _trafficNotifier,
                builder: (context, traffic, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.swap_vert_rounded,
                            size: 16,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            s.trafficLabel,
                            style: textTheme.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _isConnected ? '↓ ${_formatSpeed(traffic.down)}' : '↓ —',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontFamily: _monoFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _isConnected ? '↑ ${_formatSpeed(traffic.up)}' : '↑ —',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          fontFamily: _monoFontFamily,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      AxisTrafficSparkline(
                        downSamples: traffic.downSamples,
                        upSamples: traffic.upSamples,
                        isConnected: _isConnected,
                        height: 30,
                      ),
                      if (_isConnected) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${s.sessionTotalLabel}: ↓${_formatBytes(traffic.sessionDown)} · ↑${_formatBytes(traffic.sessionUp)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            fontFamily: _monoFontFamily,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: MdSpacing.xs + 4),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: MdShape.largeIncreasedRadius,
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: cs.secondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _isConnected ? s.vpnActive : s.vpnInactive,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<String>(
                        valueListenable: _uptimeNotifier,
                        builder: (context, uptime, _) {
                          return Text(
                            _isConnected ? uptime : '00:00',
                            style: textTheme.titleLarge?.copyWith(
                              fontFamily: _monoFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  Text(
                    selectedPing != null ? '$selectedPing ms • VPN' : 'VPN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final connectButton = _isConnected && !_isConnecting
        ? AxisConnectButton(
            isConnected: true,
            isBusy: false,
            label: s.disconnect,
            sublabel: '',
            onPressed: _handleConnect,
          )
        : AxisConnectButton(
            isConnected: _isConnected,
            isBusy: _isConnecting,
            label: _isConnecting
                ? (_isConnected ? s.disconnecting : s.check)
                : (_isConnected ? s.disconnect : s.connect),
            sublabel: _isConnecting
                ? s.switching
                : (_selectedServer != null
                      ? _displayServerNameFromRaw(_selectedServer!)
                      : s.selectServer),
            onPressed: _handleConnect,
          );

    if (isCompact) {
      return LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 96),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 124).clamp(0.0, double.infinity),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      heroCard,
                      const SizedBox(height: MdSpacing.sm),
                      serverCard,
                      const SizedBox(height: MdSpacing.xs + 4),
                      subscriptionCard,
                      const SizedBox(height: MdSpacing.xs + 4),
                      statsRow,
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: MdSpacing.md),
                    child: connectButton,
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(MdSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            heroCard,
            const SizedBox(height: MdSpacing.sm),
            serverCard,
            const SizedBox(height: MdSpacing.xs + 4),
            subscriptionCard,
            const SizedBox(height: MdSpacing.xs + 4),
            statsRow,
            const SizedBox(height: MdSpacing.md),
            connectButton,
          ],
        ),
      ),
    );
  }

  Future<void> _selectInSelector(
    MihomoSelectorGroup group,
    String nodeName,
  ) async {
    if (!group.isSelectable) return;
    final ok = await _coreService.selectInSelector(group.name, nodeName);
    if (!mounted || !ok) return;
    setState(() {
      _selectedServer = nodeName;
      _reloadServersData();
    });
    _emitConfigChange({
      ...widget.config,
      'selectedServer': nodeName,
      'selectorSelections': _coreService.selectorSelections,
    });
    if (_isConnected) {
      unawaited(_coreService.updateActiveServer(nodeName));
      unawaited(_refreshPublicIp(previousIp: _ipInfo.ip, attempts: 6));
    }
  }

  void _showExportCustomServersDialog(List<ServerEntry> customServers) {
    final exportable = ServerExportService.filterExportableServers(customServers);
    if (exportable.isEmpty) return;
    final plainText = ServerExportService.formatLinksAsText(exportable);
    final base64Bundle = ServerExportService.encodeLinksAsBase64Bundle(exportable);

    showDialog<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
          title: Text('${s.exportCustomServers} (${exportable.length})'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  constraints: const BoxConstraints(maxHeight: 180),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: MdShape.mediumRadius,
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      plainText,
                      style: TextStyle(
                        fontFamily: _monoFontFamily,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: plainText));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.bundleCopied)),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(s.copyPlainLinks),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: base64Bundle));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.bundleCopied)),
                        );
                      },
                      icon: const Icon(Icons.code_rounded, size: 16),
                      label: Text(s.copyBase64Bundle),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.ok),
            ),
          ],
        );
      },
    );
  }

  Widget _selectorGroupCard(
    MihomoSelectorGroup group,
    ColorScheme cs, {
    String query = '',
  }) {
    final favorites = widget.config['favorites'] as List<String>? ?? [];
    final nodes = [...group.all];
    if (_showFavoritesOnly) {
      nodes.retainWhere((n) => favorites.contains(n));
    }
    if (_pingHealthFilter != PingHealthFilter.all) {
      nodes.retainWhere(
        (n) => PingHealthSummary.matches(_pingByServer[n], _pingHealthFilter),
      );
    }
    if (query.isNotEmpty) {
      nodes.retainWhere(
        (n) =>
            _displayServerNameFromRaw(n).toLowerCase().contains(query) ||
            n.toLowerCase().contains(query),
      );
    }
    if (nodes.isEmpty) return const SizedBox.shrink();
    if (_sortByPing) {
      nodes.sort(
        (a, b) =>
            (_pingByServer[a] ?? 999999).compareTo(_pingByServer[b] ?? 999999),
      );
    }
    return AxisProxyGroupCard(
      title: group.name,
      subtitle:
          '${group.type}${group.now != null ? ' • ${_displayServerNameFromRaw(group.now!)}' : ''}',
      count: nodes.length,
      forceExpanded: query.isNotEmpty,
      childrenBuilder: (context) {
        return List<Widget>.generate(nodes.length, (index) {
          final node = nodes[index];
          final isSelected = group.now == node;
          final pingMs = _pingByServer[node];
          final isFavorite = favorites.contains(node);
          final cc = _displayCountryCodeFromRaw(node);
          return AxisSegmentedServerTile(
            index: index,
            totalCount: nodes.length,
            selected: isSelected,
            leading: AxisSelectionBadge(
              selected: isSelected,
              color: isSelected ? cs.primary : cs.surfaceContainerHighest,
              child: (_hasSupportedFlag(cc) && !isSelected)
                  ? _countryFlag(cc!, width: 22, height: 16, radius: 4)
                  : Icon(
                      isSelected
                          ? Icons.check_rounded
                          : (group.isSelectable
                              ? Icons.public_rounded
                              : Icons.auto_awesome_rounded),
                      size: 18,
                      color: isSelected ? cs.onPrimary : cs.onSurfaceVariant,
                    ),
            ),
            title: _displayServerNameFromRaw(node),
            pingMs: pingMs,
            timedOutLabel: s.timedOut,
            isFavorite: isFavorite,
            onToggleFavorite: () {
              final newFavorites = List<String>.from(favorites);
              if (isFavorite) {
                newFavorites.remove(node);
              } else {
                newFavorites.add(node);
              }
              _emitConfigChange({
                ...widget.config,
                'favorites': newFavorites,
              });
            },
            onTap: group.isSelectable
                ? () => _selectInSelector(group, node)
                : null,
          );
        });
      },
    );
  }

  Future<void> _selectActiveProfile(SubscriptionGroup group) async {
    _coreService.applyActiveSubscriptionId(group.id);
    setState(() {
      _subscriptionName = group.name;
      _reloadServersData();
    });
    _emitConfigChange({
      ...widget.config,
      'activeSubscriptionId': group.id,
      'subscriptionName': group.name,
    });
    if (_isConnected) {
      await _coreService.stop();
      final started = await _coreService.initAndStart();
      if (!mounted) return;
      if (!started) {
        setState(() {
          _isConnected = false;
          _ipInfo = IpInfo(s.disconnected, null);
        });
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.connectFailed)),
        );
      } else {
        setState(() => _reloadServersData());
      }
    }
  }

  Widget _servers(ColorScheme cs) => FutureBuilder<List<SubscriptionGroup>>(
    future: _subscriptionsFuture,
    builder: (context, snap) {
      final groups = snap.data ?? const <SubscriptionGroup>[];
      final favorites = widget.config['favorites'] as List<String>? ?? [];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MdSpacing.md,
              MdSpacing.md,
              MdSpacing.md,
              MdSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: _proxySearchNotifier,
                  builder: (context, query, _) {
                    return Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: MdShape.fullRadius,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: MdSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: MdSpacing.xs),
                          Expanded(
                            child: TextField(
                              controller: _proxySearchController,
                              onChanged: (v) => _proxySearchNotifier.value =
                                  v.trim().toLowerCase(),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                isDense: true,
                                filled: false,
                                hintText: s.searchServer,
                                hintStyle: TextStyle(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          if (query.isNotEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: cs.onSurfaceVariant,
                              ),
                              onPressed: () {
                                _proxySearchController.clear();
                                _proxySearchNotifier.value = '';
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: MdSpacing.sm),
                Builder(
                  builder: (context) {
                    final compactToolbar =
                        MediaQuery.sizeOf(context).width < 600;
                    return AxisConnectedButtonRow(
                      items: [
                        AxisConnectedButtonItem(
                          leading: _isPingingAll
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : null,
                          icon: _isPingingAll
                              ? null
                              : Icons.network_ping_rounded,
                          label: s.pingAll,
                          showLabel: !compactToolbar,
                          onPressed: _isPingingAll ? null : _pingAllServers,
                        ),
                        AxisConnectedButtonItem(
                          leading: _isSelectingFastest
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : null,
                          icon: _isSelectingFastest ? null : Icons.bolt_rounded,
                          label: s.fastestServer,
                          showLabel: !compactToolbar,
                          onPressed: _isSelectingFastest
                              ? null
                              : _selectFastestServer,
                        ),
                        AxisConnectedButtonItem(
                          icon: _sortByPing ? Icons.sort : Icons.sort_by_alpha,
                          label: s.sortByPing,
                          showLabel: !compactToolbar,
                          selected: _sortByPing,
                          onPressed: () =>
                              setState(() => _sortByPing = !_sortByPing),
                        ),
                        AxisConnectedButtonItem(
                          icon: _showFavoritesOnly
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          label: s.showFavoritesOnly,
                          showLabel: !compactToolbar,
                          selected: _showFavoritesOnly,
                          onPressed: () => setState(
                            () => _showFavoritesOnly = !_showFavoritesOnly,
                          ),
                        ),
                        AxisConnectedButtonItem(
                          icon: Icons.add_rounded,
                          label: s.addServer,
                          showLabel: !compactToolbar,
                          onPressed: _showAddServerDialog,
                        ),
                      ],
                    );
                  },
                ),
                if (_pingByServer.values.any((v) => v != null)) ...[
                  const SizedBox(height: MdSpacing.xs + 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: AxisPingHealthStrip(
                          pingByServer: _pingByServer,
                          selectedFilter: _pingHealthFilter,
                          onFilterChanged: (filter) =>
                              setState(() => _pingHealthFilter = filter),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: s.clearPings,
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        onPressed: () {
                          setState(() {
                            _pingByServer = {};
                            _latencyTracker.clear();
                            _pingHealthFilter = PingHealthFilter.all;
                          });
                        },
                        icon: const Icon(Icons.clear_all_rounded),
                      ),
                    ],
                  ),
                ],
                if (_showFavoritesOnly ||
                    _pingHealthFilter != PingHealthFilter.all ||
                    _selectedProtocolFilter != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.filter_alt_off_rounded, size: 16),
                        label: Text(s.resetFilters),
                        onPressed: () => setState(() {
                          _showFavoritesOnly = false;
                          _pingHealthFilter = PingHealthFilter.all;
                          _selectedProtocolFilter = null;
                        }),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: _proxySearchNotifier,
              builder: (context, query, _) {
                return FutureBuilder<List<ServerEntry>>(
                  future: _customServersFuture,
                  builder: (context, customSnap) {
                    final customList = (customSnap.data ?? const <ServerEntry>[])
                        .where((e) => e.source == 'custom')
                        .toList();
                    return FutureBuilder<List<MihomoSelectorGroup>>(
                      future: _selectorsFuture,
                      builder: (context, selSnap) {
                        final selectors =
                            selSnap.data ?? const <MihomoSelectorGroup>[];
                        final hasAnyServers =
                            selectors.isNotEmpty ||
                            customList.isNotEmpty ||
                            groups.any((g) => g.servers.isNotEmpty);
                        if (!hasAnyServers) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.cloud_off_rounded,
                                    size: 56,
                                    color: cs.onSurface.withValues(alpha: 0.3),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    s.noServersHint,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: cs.onSurface.withValues(
                                        alpha: 0.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        final availableProtocols =
                            ProtocolFilterHelper.availableProtocols(
                              customList.map((e) => e.link),
                            );
                        final filteredCustom = customList.where((e) {
                          if (_showFavoritesOnly &&
                              !favorites.contains(e.name)) {
                            return false;
                          }
                          if (_selectedProtocolFilter != null &&
                              !ProtocolFilterHelper.matches(
                                e.link,
                                _selectedProtocolFilter,
                              )) {
                            return false;
                          }
                          if (_pingHealthFilter != PingHealthFilter.all &&
                              !PingHealthSummary.matches(
                                _pingByServer[e.name],
                                _pingHealthFilter,
                              )) {
                            return false;
                          }
                          if (query.isNotEmpty &&
                              !_displayServerName(e)
                                  .toLowerCase()
                                  .contains(query) &&
                              !e.name.toLowerCase().contains(query)) {
                            return false;
                          }
                          return true;
                        }).toList();
                        return ListView(
                          padding: EdgeInsets.fromLTRB(
                            MdSpacing.md,
                            MdSpacing.xs,
                            MdSpacing.md,
                            MediaQuery.sizeOf(context).width < 600
                                ? 96
                                : MdSpacing.xs,
                          ),
                          children: [
                            ...selectors.map(
                              (g) => _selectorGroupCard(g, cs, query: query),
                            ),
                            if (filteredCustom.isNotEmpty)
                              AxisProxyGroupCard(
                                title: s.customServers,
                                subtitle:
                                    '${filteredCustom.length} ${s.proxiesCount}',
                                count: filteredCustom.length,
                                forceExpanded: query.isNotEmpty,
                                childrenBuilder: (context) {
                                  return [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      alignment: WrapAlignment.spaceBetween,
                                      children: [
                                        if (availableProtocols.length >= 2)
                                          ...availableProtocols.map((proto) {
                                            final sel =
                                                _selectedProtocolFilter == proto;
                                            return FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text(proto),
                                              selected: sel,
                                              onSelected: (_) => setState(() {
                                                _selectedProtocolFilter =
                                                    sel ? null : proto;
                                              }),
                                            );
                                          }),
                                        TextButton.icon(
                                          onPressed: () =>
                                              _showExportCustomServersDialog(
                                                filteredCustom,
                                              ),
                                          icon: const Icon(
                                            Icons.ios_share_rounded,
                                            size: 16,
                                          ),
                                          label: Text(s.exportCustomServers),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    ...List<Widget>.generate(
                                      filteredCustom.length,
                                      (index) => _proxyTile(
                                        filteredCustom[index],
                                        cs,
                                        index: index,
                                        totalCount: filteredCustom.length,
                                      ),
                                    ),
                                  ];
                                },
                              ),
                          ],
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      );
    },
  );

  Widget _profiles(ColorScheme cs) => FutureBuilder<List<SubscriptionGroup>>(
    future: _subscriptionsFuture,
    builder: (context, snap) {
      final rawGroups = snap.data ?? const <SubscriptionGroup>[];
      final filteredGroups = SubscriptionSortService.filterByQuery(
        rawGroups,
        _profileSearchController.text,
      );
      final groups = SubscriptionSortService.sort(
        filteredGroups,
        _subscriptionSortMode,
      );
      final totalServersCount = SubscriptionSortService.totalServers(rawGroups);
      final activeId = _coreService.activeSubscriptionId ?? (rawGroups.isNotEmpty ? rawGroups.first.id : null);
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _showAddSubscriptionDialog,
                      icon: const Icon(Icons.playlist_add),
                      label: Text(s.addSubscription),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showImportYamlProfileDialog,
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: Text(s.importYamlProfile),
                    ),
                    if (rawGroups.length > 1)
                      FilledButton.tonalIcon(
                        onPressed: _isSyncingAllSubs
                            ? null
                            : () => _refreshAllSubscriptions(rawGroups),
                        icon: _isSyncingAllSubs
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(s.updateAllSubs),
                      ),
                  ],
                ),
                if (rawGroups.length > 1) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _profileSearchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: s.splitTunnelSearchHint,
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            suffixIcon: _profileSearchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 16),
                                    onPressed: () {
                                      _profileSearchController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PopupMenuButton<SubscriptionSortMode>(
                        tooltip: s.sortByPing,
                        initialValue: _subscriptionSortMode,
                        onSelected: (mode) =>
                            setState(() => _subscriptionSortMode = mode),
                        icon: const Icon(Icons.sort_rounded),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: SubscriptionSortMode.updated,
                            child: Text(s.subUpdatedPrefix),
                          ),
                          PopupMenuItem(
                            value: SubscriptionSortMode.name,
                            child: Text(s.name),
                          ),
                          PopupMenuItem(
                            value: SubscriptionSortMode.servers,
                            child: Text(s.proxiesCount),
                          ),
                          PopupMenuItem(
                            value: SubscriptionSortMode.remainingQuota,
                            child: Text(s.trafficLabel),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$totalServersCount',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? Center(
                    child: Text(
                      s.noServersHint,
                      style: TextStyle(
                        fontSize: 16,
                        color: cs.onSurface.withValues(alpha: 0.4),
                      ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      4,
                      12,
                      MediaQuery.sizeOf(context).width < 600 ? 96 : 16,
                    ),
                    children: groups.map((group) {
                      final isActive = group.id == activeId;
                      return GestureDetector(
                        onSecondaryTapDown: (details) =>
                            _showSubscriptionContextMenu(
                              group,
                              details.globalPosition,
                            ),
                        child: Card(
                          elevation: isActive ? 2 : 1,
                          color: isActive ? cs.primaryContainer : null,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: Icon(
                              isActive ? Icons.check_circle_rounded : Icons.cloud_done_outlined,
                              color: cs.primary,
                            ),
                            title: Text(
                              group.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              group.lastUpdatedAt != null
                                  ? '${group.servers.length} ${s.proxiesCount} · ${_formatLastUpdated(group.lastUpdatedAt!)}'
                                  : '${group.servers.length} ${s.proxiesCount}',
                            ),
                            onTap: isActive ? null : () => _selectActiveProfile(group),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    Icons.code_rounded,
                                    color: group.hasActiveScript
                                        ? cs.primary
                                        : null,
                                  ),
                                  tooltip: s.editScript,
                                  onPressed: () => _showEditScriptDialog(group),
                                ),
                                if (MediaQuery.sizeOf(context).width < 600)
                                  PopupMenuButton<String>(
                                    onSelected: (action) {
                                      if (action == 'sync') {
                                        _refreshSubscription(group);
                                      } else if (action == 'copy_url') {
                                        Clipboard.setData(
                                          ClipboardData(text: group.url.trim()),
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              SnackBar(
                                                content: Text(s.linkCopied),
                                              ),
                                            );
                                      } else if (action == 'qr') {
                                        _showSubscriptionQrDialog(group);
                                      } else if (action == 'rename') {
                                        _showRenameSubscriptionDialog(group);
                                      } else if (action == 'delete') {
                                        _deleteSubscription(group);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'sync',
                                        child: ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.sync_rounded),
                                          title: Text(s.syncSubscription),
                                        ),
                                      ),
                                      if (group.url.trim().isNotEmpty) ...[
                                        PopupMenuItem(
                                          value: 'copy_url',
                                          child: ListTile(
                                            dense: true,
                                            leading: const Icon(
                                              Icons.copy_rounded,
                                            ),
                                            title: Text(s.copyUrl),
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'qr',
                                          child: ListTile(
                                            dense: true,
                                            leading: const Icon(
                                              Icons.qr_code_rounded,
                                            ),
                                            title: Text(s.qrCode),
                                          ),
                                        ),
                                      ],
                                      PopupMenuItem(
                                        value: 'rename',
                                        child: ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.edit),
                                          title: Text(s.renameSubscription),
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.delete_outline_rounded),
                                          title: Text(s.deleteSubscription),
                                        ),
                                      ),
                                    ],
                                  )
                                else ...[
                                  IconButton(
                                    icon: const Icon(Icons.sync_rounded),
                                    tooltip: s.syncSubscription,
                                    onPressed: () => _refreshSubscription(group),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.edit),
                                    tooltip: s.renameSubscription,
                                    onPressed: () =>
                                        _showRenameSubscriptionDialog(group),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                    tooltip: s.deleteSubscription,
                                    onPressed: () => _deleteSubscription(group),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      );
    },
  );

  static const String _defaultExtensionScriptTemplate = '''// Profile extension script (Clash Verge format)
function main(config, profileName) {
  if (!config) return config;

  return config;
}
''';

  Future<void> _showEditScriptDialog(SubscriptionGroup group) async {
    final initialScript = group.extensionScript.trim().isEmpty
        ? _defaultExtensionScriptTemplate
        : group.extensionScript;
    final scriptCtrl = TextEditingController(text: initialScript);
    bool enabled = group.extensionScriptEnabled;
    String? statusMsg;
    bool statusIsError = false;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final isCompact = MediaQuery.sizeOf(ctx).width < 600;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> testScript() async {
              final err = await _coreService.validateExtensionScript(
                scriptCtrl.text,
                profileName: group.name,
              );
              if (!dialogCtx.mounted) return;
              setDialogState(() {
                if (err == null) {
                  statusIsError = false;
                  statusMsg = s.scriptTestOk;
                } else {
                  statusIsError = true;
                  statusMsg = err;
                }
              });
            }

            Future<void> pasteScript() async {
              final data = await Clipboard.getData(Clipboard.kTextPlain);
              final text = data?.text ?? '';
              if (text.isNotEmpty) {
                setDialogState(() {
                  scriptCtrl.text = text;
                  statusMsg = null;
                });
              }
            }

            void resetScript() {
              setDialogState(() {
                scriptCtrl.text = _defaultExtensionScriptTemplate;
                statusMsg = null;
              });
            }

            Future<void> saveScript() async {
              final text = scriptCtrl.text.trim();
              final isDefault =
                  text == _defaultExtensionScriptTemplate.trim();
              if (enabled && text.isNotEmpty && !isDefault) {
                final err = await _coreService.validateExtensionScript(
                  text,
                  profileName: group.name,
                );
                if (err != null) {
                  if (!dialogCtx.mounted) return;
                  setDialogState(() {
                    statusIsError = true;
                    statusMsg = err;
                  });
                  return;
                }
              }
              setDialogState(() => isSaving = true);
              await _coreService.setSubscriptionScript(
                group.id,
                isDefault ? '' : scriptCtrl.text,
                enabled: enabled,
              );
              if (mounted) {
                setState(() => _reloadServersData());
              }
              final isActive =
                  (_coreService.activeSubscriptionId ?? '') == group.id ||
                  _coreService.activeSubscriptionId == null;
              if (_isConnected && isActive) {
                await _coreService.stop();
                await _coreService.initAndStart();
                unawaited(_refreshPublicIp());
              }
              if (!ctx.mounted || !mounted) return;
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(s.scriptSaved)),
              );
            }

            final snippetRow = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: LinkImportService.scriptSnippets.map((snippet) {
                  final label = switch (snippet.id) {
                    'doh_dns' => s.snippetDohDns,
                    'prepend_rules' => s.snippetPrependRules,
                    'filter_info_nodes' => s.snippetFilterInfo,
                    'url_test_group' => s.snippetUrlTest,
                    _ => snippet.id,
                  };
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.bolt_rounded, size: 15),
                      label: Text(label),
                      onPressed: isSaving
                          ? null
                          : () {
                              setDialogState(() {
                                scriptCtrl.text = snippet.code;
                                scriptCtrl.selection = TextSelection.collapsed(
                                  offset: snippet.code.length,
                                );
                                statusMsg = null;
                              });
                            },
                    ),
                  );
                }).toList(),
              ),
            );

            final hintBox = Container(
              padding: const EdgeInsets.all(MdSpacing.sm),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.6),
                borderRadius: MdShape.mediumRadius,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: cs.onSecondaryContainer,
                  ),
                  const SizedBox(width: MdSpacing.xs),
                  Expanded(
                    child: Text(
                      s.scriptHint,
                      style: textTheme.bodySmall?.copyWith(
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            );

            final editorField = TextField(
              controller: scriptCtrl,
              enabled: !isSaving,
              expands: true,
              maxLines: null,
              minLines: null,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(
                fontFamily: _monoFontFamily,
                fontSize: 13,
                height: 1.45,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                contentPadding: const EdgeInsets.all(MdSpacing.sm),
                border: OutlineInputBorder(
                  borderRadius: MdShape.largeRadius,
                  borderSide: BorderSide(color: cs.outlineVariant),
                ),
              ),
            );

            final statusBanner = statusMsg == null
                ? const SizedBox.shrink()
                : Container(
                    margin: const EdgeInsets.only(top: MdSpacing.xs),
                    padding: const EdgeInsets.symmetric(
                      horizontal: MdSpacing.sm,
                      vertical: MdSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: statusIsError
                          ? cs.errorContainer
                          : cs.primaryContainer,
                      borderRadius: MdShape.mediumRadius,
                    ),
                    child: Text(
                      statusMsg!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: statusIsError
                            ? cs.onErrorContainer
                            : cs.onPrimaryContainer,
                      ),
                    ),
                  );

            if (isCompact) {
              return Dialog.fullscreen(
                child: Scaffold(
                  backgroundColor: cs.surface,
                  appBar: AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: isSaving ? null : () => Navigator.pop(ctx),
                    ),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.editScript,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          group.name,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      Switch(
                        value: enabled,
                        onChanged: isSaving
                            ? null
                            : (v) => setDialogState(() => enabled = v),
                      ),
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: FilledButton(
                          onPressed: isSaving ? null : saveScript,
                          child: isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(s.save),
                        ),
                      ),
                    ],
                  ),
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          hintBox,
                          const SizedBox(height: 8),
                          snippetRow,
                          const SizedBox(height: MdSpacing.xs),
                          Expanded(child: editorField),
                          statusBanner,
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              IconButton.filledTonal(
                                tooltip: s.wizardPaste,
                                icon: const Icon(Icons.content_paste_rounded),
                                onPressed: isSaving ? null : pasteScript,
                              ),
                              const SizedBox(width: 8),
                              IconButton.filledTonal(
                                tooltip: s.scriptReset,
                                icon: const Icon(Icons.restart_alt_rounded),
                                onPressed: isSaving ? null : resetScript,
                              ),
                              const Spacer(),
                              FilledButton.tonalIcon(
                                onPressed: isSaving ? null : testScript,
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text(s.scriptTest),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: MdShape.extraLargeRadius,
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: MdShape.mediumRadius,
                    ),
                    child: Icon(Icons.code_rounded, color: cs.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.editScript,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          group.name,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: enabled,
                    onChanged: isSaving
                        ? null
                        : (v) => setDialogState(() => enabled = v),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: SizedBox(
                  width: double.maxFinite,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      hintBox,
                      const SizedBox(height: 8),
                      snippetRow,
                      const SizedBox(height: MdSpacing.xs),
                      SizedBox(height: 300, child: editorField),
                      statusBanner,
                    ],
                  ),
                ),
              ),
              actions: [
                IconButton(
                  tooltip: s.wizardPaste,
                  icon: const Icon(Icons.content_paste_rounded),
                  onPressed: isSaving ? null : pasteScript,
                ),
                IconButton(
                  tooltip: s.scriptReset,
                  icon: const Icon(Icons.restart_alt_rounded),
                  onPressed: isSaving ? null : resetScript,
                ),
                TextButton.icon(
                  onPressed: isSaving ? null : testScript,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(s.scriptTest),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(ctx),
                  child: Text(s.cancel),
                ),
                FilledButton(
                  onPressed: isSaving ? null : saveScript,
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(s.save),
                ),
              ],
            );
          },
        );
      },
    );
    scriptCtrl.dispose();
  }

  Widget _proxyTile(
    ServerEntry entry,
    ColorScheme cs, {
    int index = 0,
    int totalCount = 1,
  }) {
    final isSelected = _selectedServer == entry.name;
    final pingMs = _pingByServer[entry.name];
    final favorites = widget.config['favorites'] as List<String>? ?? [];
    final isFavorite = favorites.contains(entry.name);
    return AxisSegmentedServerTile(
      index: index,
      totalCount: totalCount,
      selected: isSelected,
      leading: AxisSelectionBadge(
        selected: isSelected,
        color: isSelected ? cs.primary : cs.surfaceContainerHighest,
        child: Icon(
          isSelected ? Icons.check_rounded : Icons.public_rounded,
          size: 18,
          color: isSelected ? cs.onPrimary : cs.onSurfaceVariant,
        ),
      ),
      title: _displayServerName(entry),
      subtitle: _proxyTypeFromLink(entry.link),
      badge: ServerSelectionService.extractProtocolBadge(entry.link),
      pingMs: pingMs,
      timedOutLabel: s.timedOut,
      isFavorite: isFavorite,
      onToggleFavorite: () {
        final newFavorites = List<String>.from(favorites);
        if (isFavorite) {
          newFavorites.remove(entry.name);
        } else {
          newFavorites.add(entry.name);
        }
        _emitConfigChange({
          ...widget.config,
          'favorites': newFavorites,
        });
      },
      onSecondaryTapDown: (details) =>
          _showServerContextMenu(entry, details.globalPosition),
      onTap: () async {
            if (_coreService.isRunning || entry.link.isEmpty) {
              final selectors = await _coreService.getSelectors();
              final targetGroup = selectors
                  .cast<MihomoSelectorGroup?>()
                  .firstWhere(
                    (g) =>
                        g != null &&
                        g.isSelectable &&
                        g.all.contains(entry.name),
                    orElse: () =>
                        selectors.cast<MihomoSelectorGroup?>().firstWhere(
                          (g) => g != null && g.isSelectable,
                          orElse: () => null,
                        ),
                  );
              if (targetGroup != null) {
                await _selectInSelector(targetGroup, entry.name);
                return;
              }
            }
            final previousServer = _selectedServer;
            setState(() => _selectedServer = entry.name);
            final selected = await _coreService.selectServer(entry.name);
            if (!mounted) return;
            if (selected && _isConnected) {
              unawaited(_coreService.updateActiveServer(entry.name));
            }
            if (!selected) {
              setState(() => _selectedServer = previousServer);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(s.unsupportedServerFormat)),
              );
              return;
            }
            if (_isConnected) {
              await _coreService.stop();
              final started = await _coreService.initAndStart();
              if (!mounted) return;
              if (!started) {
                setState(() {
                  _isConnected = false;
                  _ipInfo = IpInfo(s.disconnected, null);
                });
                if (!mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(s.switchFailed)));
                return;
              }
            }
            _emitConfigChange({...widget.config, 'selectedServer': entry.name});

            if (_isConnected) {
              unawaited(_refreshPublicIp(previousIp: _ipInfo.ip, attempts: 8));
            }
          },
    );
  }

  Future<void> _showServerContextMenu(
    ServerEntry entry,
    Offset position,
  ) async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'export',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.ios_share_rounded),
            title: Text(s.exportServer),
          ),
        ),
        PopupMenuItem(
          value: 'copy_name',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.copy_rounded),
            title: Text(s.copyServerName),
          ),
        ),
        if (entry.source == 'custom') ...[
          PopupMenuItem(
            value: 'duplicate',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.control_point_duplicate_rounded),
              title: Text(s.duplicateServer),
            ),
          ),
          PopupMenuItem(
            value: 'rename',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.edit),
              title: Text(s.renameSubscription),
            ),
          ),
        ],
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(s.deleteServer),
          ),
        ),
      ],
    );
    if (!mounted) return;
    if (selected == 'export') {
      _showServerExportDialog(entry);
    } else if (selected == 'copy_name') {
      Clipboard.setData(ClipboardData(text: _displayServerName(entry)));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.linkCopied)),
      );
    } else if (selected == 'duplicate') {
      if (entry.source == 'custom' && entry.link.trim().isNotEmpty) {
        final ok = await _coreService.addCustomServer(
          name: '${entry.name} (copy)',
          link: entry.link,
        );
        if (!mounted) return;
        if (ok) {
          setState(() => _reloadServersData());
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(s.serverDuplicated)),
          );
        }
      }
    } else if (selected == 'rename') {
      if (entry.source == 'custom') {
        await _showRenameCustomServerDialog(entry);
      }
    } else if (selected == 'delete') {
      await _deleteServer(entry);
    }
  }

  Future<void> _deleteServer(ServerEntry entry) async {
    final ok = await _coreService.deleteServer(entry);
    if (!mounted) return;
    if (ok) {
      final favorites = List<String>.from(
        widget.config['favorites'] as List<String>? ?? [],
      );
      favorites.remove(entry.name);
      if (_selectedServer == entry.name) {
        _selectedServer = null;
        _ipInfo = IpInfo(s.disconnected, null);
      }
      _emitConfigChange({
        ...widget.config,
        'favorites': favorites,
        'selectedServer': _selectedServer,
      });
      setState(() => _reloadServersData());
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.serverDeleted)));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.serverDeleteFailed)));
    }
  }

  Future<void> _showServerExportDialog(ServerEntry entry) async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.exportServer),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: QrImageView(
                    data: entry.link,
                    version: QrVersions.auto,
                    size: 220,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: TextEditingController(text: entry.link),
                  readOnly: true,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: s.serverLink,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: entry.link));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(s.linkCopied)));
            },
            icon: const Icon(Icons.copy_rounded),
            label: Text(s.copyLink),
          ),
        ],
      ),
    );
  }

  Future<void> _showRenameCustomServerDialog(ServerEntry entry) async {
    final nameCtrl = TextEditingController(text: entry.name);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.renameSubscription),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SizedBox(
            width: double.maxFinite,
            child: TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: s.name,
                border: const OutlineInputBorder(),
              ),
              autofocus: true,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final newName = nameCtrl.text.trim();
              final ok = await _coreService.renameCustomServer(
                entry: entry,
                newName: newName,
                fallbackNameFromLink: _decodeDisplayName(
                  _displayServerNameFromRaw(entry.link),
                ),
              );
              if (!ctx.mounted || !mounted) return;
              Navigator.pop(ctx);
              if (!ok) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(s.serverAddFailed)));
                return;
              }

              final favorites = List<String>.from(
                widget.config['favorites'] as List<String>? ?? [],
              );
              // Обновим локальный state через полную подгрузку избранного/выбранного
              if (_selectedServer == entry.name) {
                setState(
                  () => _selectedServer = newName.isNotEmpty
                      ? newName
                      : entry.name,
                );
              }
              if (_selectedServer != null && favorites.contains(entry.name)) {
                favorites.remove(entry.name);
                if (newName.isNotEmpty) favorites.add(newName);
              }
              _emitConfigChange({
                ...widget.config,
                'favorites': favorites,
                'selectedServer': _selectedServer,
              });
              setState(() => _reloadServersData());
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
  }

  Widget _settings(ColorScheme cs) {
    final textTheme = Theme.of(context).textTheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, isCompact ? 96 : 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
          child: Text(
            s.settingsLabel,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
        ),
        _settingsSectionTile(
          cs: cs,
          index: 0,
          total: 5,
          icon: Icons.public_rounded,
          badgeBg: cs.primaryContainer,
          badgeFg: cs.onPrimaryContainer,
          title: s.networkSettings,
          subtitle: s.networkSettingsDesc,
          onTap: () => _openSettingsPage(
            s.networkSettings,
            Icons.public_rounded,
            _networkSettings,
          ),
        ),
        _settingsSectionTile(
          cs: cs,
          index: 1,
          total: 5,
          icon: Icons.tune_rounded,
          badgeBg: cs.secondaryContainer,
          badgeFg: cs.onSecondaryContainer,
          title: s.appSettings,
          subtitle: s.appSettingsDesc,
          onTap: () =>
              _openSettingsPage(s.appSettings, Icons.tune_rounded, _appSettings),
        ),
        _settingsSectionTile(
          cs: cs,
          index: 2,
          total: 5,
          icon: Icons.palette_rounded,
          badgeBg: cs.tertiaryContainer,
          badgeFg: cs.onTertiaryContainer,
          title: s.interfaceSettings,
          subtitle: s.interfaceSettingsDesc,
          onTap: () => _openSettingsPage(
            s.interfaceSettings,
            Icons.palette_rounded,
            _interfaceSettings,
          ),
        ),
        _settingsSectionTile(
          cs: cs,
          index: 3,
          total: 5,
          icon: Icons.monitor_heart_rounded,
          badgeBg: cs.primaryContainer,
          badgeFg: cs.onPrimaryContainer,
          title: s.liveMonitor,
          subtitle: s.liveMonitorDesc,
          onTap: () => _showLiveMonitorDialog(),
        ),
        _settingsSectionTile(
          cs: cs,
          index: 4,
          total: 5,
          icon: Icons.troubleshoot_rounded,
          badgeBg: cs.secondaryContainer,
          badgeFg: cs.onSecondaryContainer,
          title: s.diagnosticsTitle,
          subtitle: s.diagnosticsDesc,
          onTap: () => _showDiagnosticsDialog(),
        ),
        const SizedBox(height: 16),
        _sectionHeader(s.about, cs),
        Card(
          elevation: 0,
          margin: EdgeInsets.only(bottom: _platform.supportsSelfUpdate ? 3 : 0),
          color: cs.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: _platform.supportsSelfUpdate
                ? const BorderRadius.vertical(
                    top: Radius.circular(24),
                    bottom: Radius.circular(8),
                  )
                : BorderRadius.circular(24),
            side: BorderSide(
              color: cs.outlineVariant.withValues(alpha: 0.55),
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.info_outline_rounded, color: cs.onPrimaryContainer),
            ),
            title: Text(
              s.about,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: FutureBuilder<PackageInfo>(
              future: _packageInfoFuture,
              builder: (context, snap) {
                final v = snap.data?.version;
                final appLine = v != null && v.isNotEmpty
                    ? 'Axis v$v · GPL-3.0'
                    : 'Axis · GPL-3.0';
                return FutureBuilder<String?>(
                  future: _coreVersionFuture,
                  builder: (context, coreSnap) {
                    final coreVer = coreSnap.data;
                    return ValueListenableBuilder<String>(
                      valueListenable: _uptimeNotifier,
                      builder: (context, uptime, _) {
                        final parts = <String>[];
                        if (coreVer != null && coreVer.isNotEmpty) {
                          parts.add('Mihomo $coreVer');
                        }
                        if (_isConnected) {
                          parts.add('Uptime $uptime');
                        }
                        if (parts.isEmpty) return Text(appLine);
                        return Text('$appLine\n${parts.join(' · ')}');
                      },
                    );
                  },
                );
              },
            ),
            trailing: Icon(
              Icons.open_in_new_rounded,
              size: 20,
              color: cs.onSurfaceVariant,
            ),
            onTap: () async {
              final Uri url = Uri.parse('https://github.com/AxisProxy/Axis');
              if (!await launchUrl(url)) debugPrint("Error launch url");
            },
          ),
        ),
        if (_platform.supportsSelfUpdate)
          Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            color: cs.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(8),
                bottom: Radius.circular(24),
              ),
              side: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.system_update_rounded,
                  color: cs.onSecondaryContainer,
                ),
              ),
              title: Text(
                s.checkForUpdates,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                _isCheckingUpdates ? s.checkingUpdates : 'GitHub Releases',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              trailing: _isCheckingUpdates
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.chevron_right_rounded,
                      color: cs.onSurfaceVariant,
                    ),
              onTap: _isCheckingUpdates
                  ? null
                  : () => _checkForUpdates(silent: false),
            ),
          ),
      ],
    );
  }

  Widget _settingsSectionTile({
    required ColorScheme cs,
    required int index,
    required int total,
    required IconData icon,
    required Color badgeBg,
    required Color badgeFg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    const outer = Radius.circular(24);
    const inner = Radius.circular(8);
    final radius = BorderRadius.vertical(
      top: index == 0 ? outer : inner,
      bottom: index == total - 1 ? outer : inner,
    );
    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: EdgeInsets.only(bottom: index < total - 1 ? 3 : 0),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: badgeFg),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
        onTap: onTap,
      ),
    );
  }

  void _openSettingsPage(
    String title,
    IconData icon,
    List<Widget> Function(ColorScheme) childrenBuilder,
  ) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (routeContext) {
              return StatefulBuilder(
                builder: (pageContext, setPageState) {
                  final pageCs = Theme.of(pageContext).colorScheme;
                  _settingsPageRefresh = () {
                    if (pageContext.mounted) {
                      setPageState(() {});
                    }
                  };
                  return Scaffold(
                    backgroundColor: pageCs.surface,
                    appBar: AppBar(
                      title: Row(
                        children: [
                          Icon(icon, color: pageCs.primary),
                          const SizedBox(width: 12),
                          Text(title),
                        ],
                      ),
                    ),
                    body: ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      children: childrenBuilder(pageCs),
                    ),
                  );
                },
              );
            },
          ),
        )
        .whenComplete(() {
          _settingsPageRefresh = null;
        });
  }

  List<Widget> _networkSettings(ColorScheme cs) => [
    if (_platform.supportsProxyModes) ...[
      _sectionHeader(s.proxyMode, cs),
      Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: RadioGroup<String>(
          groupValue: _coreService.currentMode,
          onChanged: (v) async {
            if (v == null) return;
            await _switchProxyMode(v);
          },
          child: Column(
            children: [
              RadioListTile<String>(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  s.sysProxy,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: CoreService.modeSysProxy,
              ),
              RadioListTile<String>(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  s.simpleProxy,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: CoreService.modeProxy,
              ),
              RadioListTile<String>(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  s.tunMode,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: CoreService.modeTun,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 28),
    ],
    if (_platform.supportsSystemService) ...[
      Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: FutureBuilder<bool>(
          future: _coreService.isServiceInstalled(),
          builder: (fbContext, snap) {
            final installed = snap.data == true;
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 6,
              ),
              leading: Icon(
                Icons.admin_panel_settings_outlined,
                color: installed ? cs.primary : cs.onSurfaceVariant,
              ),
              title: Text(
                s.serviceSectionTitle,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: Text(
                snap.connectionState == ConnectionState.waiting && !snap.hasData
                    ? s.serviceChecking
                    : (installed ? s.serviceInstalled : s.serviceNotInstalled),
              ),
              trailing: installed
                  ? OutlinedButton.icon(
                      onPressed: _isManagingService
                          ? null
                          : _uninstallServiceWithFeedback,
                      icon: _isManagingService
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: cs.error,
                            ),
                      label: Text(
                        s.serviceRemoveBtn,
                        style: TextStyle(color: cs.error),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: _isManagingService
                          ? null
                          : () async {
                              final ok = await _installServiceWithDialog();
                              if (!mounted) return;
                              if (!ok) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(s.adminRightsFailed)),
                                );
                              }
                            },
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(s.serviceInstallBtn),
                    ),
            );
          },
        ),
      ),
      const SizedBox(height: 28),
    ],
    _sectionHeader(s.customDns, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                s.customDns,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: widget.config['customDnsEnabled'] ?? false,
              onChanged: (v) {
                _emitConfigChange({...widget.config, 'customDnsEnabled': v});
                _coreService.applySettings(
                  _buildCoreSettings(
                    customDnsEnabled: v,
                    dnsPrimary: _dnsPrimaryController.text.trim(),
                    dnsSecondary: _dnsSecondaryController.text.trim(),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dnsPrimaryController,
              decoration: InputDecoration(
                labelText: s.primaryDns,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              onChanged: (v) =>
                  _emitConfigChange({...widget.config, 'dnsPrimary': v}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dnsSecondaryController,
              decoration: InputDecoration(
                labelText: s.secondaryDns,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              onChanged: (v) =>
                  _emitConfigChange({...widget.config, 'dnsSecondary': v}),
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                s.dnsPresetsLabel,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: DnsPresets.all.map((preset) {
                  final selected =
                      (widget.config['customDnsEnabled'] == true) &&
                      preset.matches(
                        _dnsPrimaryController.text,
                        _dnsSecondaryController.text,
                      );
                  return FilterChip(
                    label: Text(preset.label),
                    selected: selected,
                    onSelected: (_) {
                      _dnsPrimaryController.text = preset.primary;
                      _dnsSecondaryController.text = preset.secondary;
                      _coreService.applySettings(
                        _buildCoreSettings(
                          customDnsEnabled: true,
                          dnsPrimary: preset.primary,
                          dnsSecondary: preset.secondary,
                        ),
                      );
                      _emitConfigChange({
                        ...widget.config,
                        'customDnsEnabled': true,
                        'dnsPrimary': preset.primary,
                        'dnsSecondary': preset.secondary,
                      });
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _isConnected
                    ? () async {
                        final ok = await _coreService.flushFakeIpCache();
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok ? s.dnsCacheFlushed : s.dnsCacheFlushFailed,
                            ),
                          ),
                        );
                      }
                    : null,
                icon: const Icon(Icons.cleaning_services_rounded, size: 18),
                label: Text(s.flushDnsCache),
              ),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 28),
    _sectionHeader(s.advancedNetwork, cs),
    _advancedNetworkCard(cs),
    const SizedBox(height: 28),
    _sectionHeader(s.pingMode, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: RadioGroup<String>(
        groupValue: _pingMode,
        onChanged: (v) {
          if (v == null) return;
          setState(() => _pingMode = v);
          _emitConfigChange({...widget.config, 'pingMode': v});
        },
        child: Column(
          children: [
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.pingProxy,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'proxy',
            ),
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.pingTcp,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'tcp',
            ),
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.pingIcmp,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'icmp',
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 28),
    _sectionHeader(s.routingMode, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'rule',
                icon: const Icon(Icons.alt_route_rounded, size: 18),
                label: Text(s.routingModeRule),
              ),
              ButtonSegment(
                value: 'global',
                icon: const Icon(Icons.language_rounded, size: 18),
                label: Text(s.routingModeGlobal),
              ),
              ButtonSegment(
                value: 'direct',
                icon: const Icon(Icons.route_rounded, size: 18),
                label: Text(s.routingModeDirect),
              ),
            ],
            selected: {
              CoreService.normalizeRoutingMode(
                widget.config['routingMode']?.toString(),
              ),
            },
            onSelectionChanged: (sel) {
              if (sel.isNotEmpty) unawaited(_switchRoutingMode(sel.first));
            },
          ),
        ),
      ),
    ),
    const SizedBox(height: 28),
    _sectionHeader(s.splitTunneling, cs),
    _splitTunnelSettingsCard(cs),
    const SizedBox(height: 28),
    _sectionHeader(s.routingRules, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.routingRulesDesc,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _showRoutingRulesDialog(),
              icon: const Icon(Icons.edit, size: 18),
              label: Text(s.editRules),
            ),
          ],
        ),
      ),
    ),
  ];

  List<Widget> _appSettings(ColorScheme cs) => [
    _sectionHeader(s.config, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          children: [
            if (_platform.supportsAutoStart) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.rocket_launch_rounded),
                title: Text(
                  s.autoStart,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: widget.config['autoStart'] ?? false,
                onChanged: (v) async {
                  await _coreService.setAutoStart(v);
                  _emitConfigChange({...widget.config, 'autoStart': v});
                },
              ),
              const Divider(height: 1),
            ],
            if (_platform.supportsStartMinimized) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.vertical_align_bottom_rounded),
                title: Text(
                  s.startMinimized,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: widget.config['startMinimized'] ?? false,
                onChanged: (v) =>
                    _emitConfigChange({...widget.config, 'startMinimized': v}),
              ),
              const Divider(height: 1),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.bolt_rounded),
              title: Text(
                s.autoConnect,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: widget.config['autoConnect'] ?? false,
              onChanged: (v) =>
                  _emitConfigChange({...widget.config, 'autoConnect': v}),
            ),
            if (_platform.supportsSelfUpdate) ...[
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.system_update_rounded),
                title: Text(
                  s.autoCheckUpdates,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                value: widget.config['autoCheckUpdates'] ?? true,
                onChanged: (v) =>
                    _emitConfigChange({...widget.config, 'autoCheckUpdates': v}),
              ),
            ],
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.sync_rounded),
              title: Text(
                s.subAutoUpdate,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              trailing: DropdownButton<int>(
                value: const [0, 6, 12, 24].contains(
                  (widget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12,
                )
                    ? ((widget.config['subAutoUpdateHours'] as num?)?.toInt() ?? 12)
                    : 12,
                underline: const SizedBox.shrink(),
                borderRadius: BorderRadius.circular(14),
                items: [
                  DropdownMenuItem(value: 0, child: Text(s.subAutoUpdateOff)),
                  DropdownMenuItem(value: 6, child: Text('6${s.subHoursShort}')),
                  DropdownMenuItem(value: 12, child: Text('12${s.subHoursShort}')),
                  DropdownMenuItem(value: 24, child: Text('24${s.subHoursShort}')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  _emitConfigChange({
                    ...widget.config,
                    'subAutoUpdateHours': v,
                  });
                },
              ),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 28),
    _sectionHeader(s.backupTitle, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.backupDesc,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _handleExportBackup,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(s.backupExport),
                ),
                OutlinedButton.icon(
                  onPressed: _handleImportBackup,
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(s.backupImport),
                ),
                if (_coreService.supportsOpenDataFolder)
                  OutlinedButton.icon(
                    onPressed: () => unawaited(_coreService.openDataFolder()),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(s.openDataFolder),
                  ),
                TextButton.icon(
                  onPressed: _handleResetSettings,
                  icon: Icon(
                    Icons.settings_backup_restore_rounded,
                    size: 18,
                    color: cs.error,
                  ),
                  label: Text(
                    s.resetSettings,
                    style: TextStyle(color: cs.error),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 28),
    _sectionHeader(s.langSwitch, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: RadioGroup<String>(
        groupValue: _currentLang,
        onChanged: (v) {
          if (v == null) return;
          _emitConfigChange({
            ...widget.config,
            'language': v,
            'isRussian': v == 'ru',
          });
        },
        child: Column(
          children: [
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.english,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'en',
            ),
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.russian,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'ru',
            ),
            RadioListTile<String>(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.chinese,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'zh',
            ),
          ],
        ),
      ),
    ),
  ];

  List<Widget> _interfaceSettings(ColorScheme cs) => <Widget>[
    _sectionHeader(s.themeMode, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: RadioGroup<String>(
        groupValue: widget.config['themeMode'] ?? 'system',
        onChanged: (v) {
          if (v == null) return;
          _emitConfigChange({...widget.config, 'themeMode': v});
        },
        child: Column(
          children: [
            RadioListTile<String>(
              secondary: const Icon(Icons.brightness_auto_rounded),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.themeSystem,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'system',
            ),
            RadioListTile<String>(
              secondary: const Icon(Icons.light_mode_rounded),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.themeLight,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'light',
            ),
            RadioListTile<String>(
              secondary: const Icon(Icons.dark_mode_rounded),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              title: Text(
                s.themeDark,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              value: 'dark',
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 28),
    if (widget.config['hasSystemAccent'] == true) ...[
      _sectionHeader(s.config, cs),
      Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.wallpaper_rounded),
            title: Text(
              s.useWallpaperAccent,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            value: widget.config['useSystemAccent'] == true,
            onChanged: (v) =>
                _emitConfigChange({...widget.config, 'useSystemAccent': v}),
          ),
        ),
      ),
      const SizedBox(height: 28),
    ],
    _sectionHeader(s.appearance, cs),
    Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            ...[Colors.blue, Colors.green, Colors.orange, Colors.red].map(
              (c) => GestureDetector(
                onTap: () {
                  if (widget.config['useSystemAccent'] == true) {
                    _emitConfigChange({
                      ...widget.config,
                      'useSystemAccent': false,
                    });
                  }
                  widget.onColorChange(c);
                },
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: cs.outline.withValues(alpha: 0.3),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              onPressed: () => _showPicker(cs),
              icon: const Icon(Icons.colorize, size: 20),
              style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
            ),
          ],
        ),
      ),
    ),
  ];

  Widget _sectionHeader(String t, ColorScheme cs) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 12),
    child: Text(
      t,
      style: TextStyle(
        color: cs.primary,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    ),
  );

  void _showPicker(ColorScheme cs) {
    final colors = <Color>[
      Colors.blue,
      Colors.indigo,
      Colors.purple,
      Colors.pink,
      Colors.red,
      Colors.deepOrange,
      Colors.orange,
      Colors.amber,
      Colors.green,
      Colors.teal,
      Colors.cyan,
      Colors.blueGrey,
    ];
    Color tempColor = widget.config['seedColor'] as Color? ?? cs.primary;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final dialogCs = Theme.of(context).colorScheme;
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            icon: Icon(Icons.palette_rounded, color: dialogCs.primary),
            title: Text(
              s.appearance,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 72,
                    decoration: BoxDecoration(
                      color: tempColor,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: dialogCs.outlineVariant),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: colors.map((color) {
                      final selected = color.toARGB32() == tempColor.toARGB32();
                      return InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setDialogState(() => tempColor = color),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? dialogCs.onSurface
                                  : dialogCs.outlineVariant,
                              width: selected ? 3 : 1,
                            ),
                          ),
                          child: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  color: color.computeLuminance() > 0.5
                                      ? Colors.black
                                      : Colors.white,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  s.cancel,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              FilledButton(
                onPressed: () {
                  widget.onColorChange(tempColor);
                  _settingsPageRefresh?.call();
                  Navigator.pop(ctx);
                },
                child: Text(
                  s.ok,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _advancedNetworkCard(ColorScheme cs) {
    final allowLan = widget.config['allowLan'] == true;
    final ipv6 = widget.config['ipv6'] == true;
    final effectivePort = _coreService.effectiveMixedPort;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.wifi_tethering_rounded),
              title: Text(
                s.allowLanTitle,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: Text(
                s.allowLanDesc,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              value: allowLan,
              onChanged: (v) async {
                if (v) {
                  _lanIpsLoaded = true;
                  _lanIpsFuture = _coreService.getLocalLanIps();
                }
                _coreService.applySettings(_buildCoreSettings(allowLan: v));
                _emitConfigChange({...widget.config, 'allowLan': v});
                if (_isConnected) {
                  await _coreService.patchRuntimeConfig({'allow-lan': v});
                }
              },
            ),
            if (allowLan) ...[
              const SizedBox(height: 8),
              FutureBuilder<List<String>>(
                future: _lanIpsFuture,
                builder: (ctx, snap) {
                  final ips = snap.data ?? const <String>[];
                  final primaryIp = ips.isNotEmpty ? ips.first : null;
                  final shareUrl = primaryIp != null
                      ? 'http://$primaryIp:$effectivePort'
                      : null;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: MdShape.mediumRadius,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lan_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            shareUrl ?? s.lanNoIpFound,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: _monoFontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: shareUrl != null
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (shareUrl != null) ...[
                          IconButton(
                            tooltip: s.copyLink,
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: shareUrl));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.lanShareUrlCopied)),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded),
                          ),
                          IconButton(
                            tooltip: s.qrCode,
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: () => _showLanShareQrDialog(shareUrl),
                            icon: const Icon(Icons.qr_code_rounded),
                          ),
                        ],
                        IconButton(
                          tooltip: s.refreshIp,
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          onPressed: () {
                            setState(() {
                              _lanIpsFuture = _coreService.getLocalLanIps();
                            });
                            _settingsPageRefresh?.call();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.looks_6_outlined),
              title: Text(
                s.ipv6Title,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: Text(
                s.ipv6Desc,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              value: ipv6,
              onChanged: (v) {
                _coreService.applySettings(_buildCoreSettings(ipv6: v));
                _emitConfigChange({...widget.config, 'ipv6': v});
              },
            ),
            if (_platform.supportsProxyModes) ...[
              const Divider(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _mixedPortController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: s.mixedPortLabel,
                        prefixIcon: const Icon(Icons.settings_ethernet_rounded),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _saveMixedPort(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonal(
                    onPressed: _saveMixedPort,
                    child: Text(s.save),
                  ),
                ],
              ),
              if (_isConnected) ...[
                const SizedBox(height: 6),
                Text(
                  s.restartToApplyPort,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ],
            const Divider(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bug_report_outlined),
              title: Text(
                s.coreLogLevelLabel,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              trailing: DropdownButton<String>(
                value: CoreService.normalizeLogLevel(
                  widget.config['logLevel']?.toString(),
                ),
                underline: const SizedBox.shrink(),
                borderRadius: BorderRadius.circular(14),
                items: CoreService.supportedLogLevels
                    .map(
                      (lvl) => DropdownMenuItem(
                        value: lvl,
                        child: Text(lvl.toUpperCase()),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  _coreService.applySettings(_buildCoreSettings(logLevel: v));
                  _emitConfigChange({...widget.config, 'logLevel': v});
                  _settingsPageRefresh?.call();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _saveMixedPort() {
    final parsed = int.tryParse(_mixedPortController.text.trim());
    if (parsed == null || parsed < 1024 || parsed > 65535) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.mixedPortInvalid)),
      );
      return;
    }
    _coreService.applySettings(_buildCoreSettings(mixedPort: parsed));
    _emitConfigChange({...widget.config, 'mixedPort': parsed});
    _settingsPageRefresh?.call();
  }

  void _showLanShareQrDialog(String shareUrl) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
          title: Text(s.allowLanTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: MdShape.largeRadius,
                ),
                child: QrImageView(
                  data: shareUrl,
                  size: 200,
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                shareUrl,
                style: TextStyle(
                  fontFamily: _monoFontFamily,
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: shareUrl));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(s.lanShareUrlCopied)),
                );
              },
              child: Text(s.copyLink),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.ok),
            ),
          ],
        );
      },
    );
  }

  void _showRoutingRulesDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => RoutingRulesDialog(
        initialRules: widget.config['routingRules'] ?? '',
        strings: s,
        monoFontFamily: _monoFontFamily,
        onSave: (nextRules) {
          _coreService.applySettings(
            _buildCoreSettings(
              dnsPrimary: _dnsPrimaryController.text.trim(),
              dnsSecondary: _dnsSecondaryController.text.trim(),
              routingRules: nextRules,
            ),
          );
          _emitConfigChange({...widget.config, 'routingRules': nextRules});
        },
      ),
    );
  }

  Widget _splitTunnelSettingsCard(ColorScheme cs) {
    final mode = (widget.config['splitTunnelMode'] ?? 'off').toString();
    final items = List<String>.from(widget.config['splitTunnelItems'] ?? const []);
    final buttonLabel = _coreService.supportsSplitTunnelManualAdd
        ? s.splitTunnelSelectProcesses
        : s.splitTunnelSelectApps;

    void applyMode(String nextMode) {
      _coreService.applySettings(
        _buildCoreSettings(
          dnsPrimary: _dnsPrimaryController.text.trim(),
          dnsSecondary: _dnsSecondaryController.text.trim(),
          splitTunnelMode: nextMode,
          splitTunnelItems: items,
        ),
      );
      _emitConfigChange({...widget.config, 'splitTunnelMode': nextMode});
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.splitTunnelDesc,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'off', label: Text(s.splitTunnelOff)),
                  ButtonSegment(
                    value: 'bypass',
                    label: Text(s.splitTunnelBypass),
                  ),
                  ButtonSegment(value: 'only', label: Text(s.splitTunnelOnly)),
                ],
                selected: {mode},
                onSelectionChanged: (selected) {
                  if (selected.isNotEmpty) applyMode(selected.first);
                },
              ),
            ),
            if (mode != 'off') ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showSplitTunnelPickerDialog(),
                    icon: const Icon(Icons.apps_rounded, size: 18),
                    label: Text('$buttonLabel (${items.length})'),
                  ),
                  if (_isConnected)
                    Text(
                      s.splitTunnelRestartHint,
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showSplitTunnelPickerDialog() async {
    final savedItems = List<String>.from(
      widget.config['splitTunnelItems'] ?? const [],
    );
    final nextItems = await showDialog<List<String>>(
      context: context,
      builder: (_) => _SplitTunnelPickerDialog(
        coreService: _coreService,
        strings: s,
        initialSelected: savedItems,
      ),
    );
    if (nextItems == null || !mounted) return;
    _coreService.applySettings(
      _buildCoreSettings(
        dnsPrimary: _dnsPrimaryController.text.trim(),
        dnsSecondary: _dnsSecondaryController.text.trim(),
        splitTunnelItems: nextItems,
      ),
    );
    _emitConfigChange({...widget.config, 'splitTunnelItems': nextItems});
  }

  Widget? _qrScanSuffixIcon(TextEditingController ctrl) {
    if (!_platform.supportsQrScanner) return null;
    return IconButton(
      tooltip: s.qrCode,
      icon: const Icon(Icons.qr_code_scanner_rounded),
      onPressed: () async {
        final scanned = await _platform.scanQrCode();
        if (scanned != null && scanned.isNotEmpty) {
          ctrl.text = scanned;
          ctrl.selection = TextSelection.collapsed(offset: scanned.length);
        }
      },
    );
  }

  Future<void> _showDiagnosticsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => DiagnosticsDialog(
        coreService: _coreService,
        strings: s,
        isConnected: _isConnected,
        monoFontFamily: _monoFontFamily,
      ),
    );
  }

  Future<void> _showLiveMonitorDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => LiveMonitorDialog(
        coreService: _coreService,
        strings: s,
        isConnected: _isConnected,
        monoFontFamily: _monoFontFamily,
        onAddQuickRule: (ruleLine) async {
          final currentRules = (widget.config['routingRules'] ?? '').toString();
          final candidate = RoutingRule.parseLine(ruleLine);
          final existingKeys = currentRules
              .split(RegExp(r'\r?\n'))
              .map(RoutingRule.parseLine)
              .whereType<RoutingRule>()
              .map((r) => r.normalizedKey())
              .toSet();
          if (candidate != null &&
              existingKeys.contains(candidate.normalizedKey())) {
            return;
          }
          final trimmed = currentRules.trimRight();
          final nextRules = trimmed.isEmpty ? ruleLine : '$trimmed\n$ruleLine';
          _coreService.applySettings(
            _buildCoreSettings(routingRules: nextRules),
          );
          _emitConfigChange({...widget.config, 'routingRules': nextRules});
        },
      ),
    );
  }
}

class _SplitTunnelPickerDialog extends StatefulWidget {
  final CoreService coreService;
  final AxisStrings strings;
  final List<String> initialSelected;

  const _SplitTunnelPickerDialog({
    required this.coreService,
    required this.strings,
    required this.initialSelected,
  });

  @override
  State<_SplitTunnelPickerDialog> createState() =>
      _SplitTunnelPickerDialogState();
}

class _SplitTunnelPickerDialogState extends State<_SplitTunnelPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _manualController = TextEditingController();
  late final Set<String> _selected = widget.initialSelected.toSet();
  bool _showSystem = false;
  bool _isLoading = true;
  List<SplitTunnelEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    final loaded = await widget.coreService.listSplitTunnelEntries();
    if (!mounted) return;
    final existingIds = loaded.map((e) => e.id).toSet();
    final combined = [...loaded];
    for (final id in _selected) {
      if (!existingIds.contains(id)) {
        combined.add(SplitTunnelEntry(id: id, name: id));
      }
    }
    setState(() {
      _entries = combined;
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _manualController.dispose();
    super.dispose();
  }

  void _addManualProcess() {
    var raw = _manualController.text.trim();
    if (raw.isEmpty) return;
    if (!raw.toLowerCase().endsWith('.exe')) {
      raw = '$raw.exe';
    }
    _manualController.clear();
    setState(() {
      _selected.add(raw);
      if (!_entries.any((e) => e.id.toLowerCase() == raw.toLowerCase())) {
        _entries = [SplitTunnelEntry(id: raw, name: raw), ..._entries];
      }
    });
  }

  void _save() {
    final nextItems = _selected.toList()..sort();
    Navigator.pop(context, nextItems);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = widget.strings;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final query = _searchController.text.trim().toLowerCase();

    final filtered = _entries.where((e) {
      if (!_showSystem && e.isSystem && !_selected.contains(e.id)) {
        return false;
      }
      if (query.isEmpty) return true;
      return e.name.toLowerCase().contains(query) ||
          e.id.toLowerCase().contains(query);
    }).toList()
      ..sort((a, b) {
        final aSel = _selected.contains(a.id);
        final bSel = _selected.contains(b.id);
        if (aSel != bSel) return aSel ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    Widget buildBody() {
      return LayoutBuilder(
        builder: (context, constraints) {
          final maxH = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height * 0.72;
          return SizedBox(
            height: maxH,
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: s.splitTunnelSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                if (widget.coreService.supportsSplitTunnelManualAdd) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualController,
                          onSubmitted: (_) => _addManualProcess(),
                          decoration: InputDecoration(
                            hintText: s.splitTunnelAddProcessHint,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _addManualProcess,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(s.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ] else ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: Text(s.splitTunnelShowSystem),
                      selected: _showSystem,
                      onSelected: (v) => setState(() => _showSystem = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: _isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, index) {
                            final item = filtered[index];
                            final checked = _selected.contains(item.id);
                            return CheckboxListTile(
                              value: checked,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.trailing,
                              secondary: item.icon != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.memory(
                                        item.icon!,
                                        width: 34,
                                        height: 34,
                                        fit: BoxFit.cover,
                                      ),
                                    )
                                  : Icon(
                                      widget.coreService
                                              .supportsSplitTunnelManualAdd
                                          ? Icons.terminal_rounded
                                          : Icons.android_rounded,
                                      color: cs.onSurfaceVariant,
                                    ),
                              title: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: item.id != item.name
                                  ? Text(
                                      item.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    )
                                  : null,
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selected.add(item.id);
                                  } else {
                                    _selected.remove(item.id);
                                  }
                                });
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (isCompact) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              s.splitTunneling,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _save,
                  child: Text(s.save),
                ),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: buildBody(),
          ),
        ),
      );
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
      title: Text(
        s.splitTunneling,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SizedBox(
          width: double.maxFinite,
          height: 460,
          child: buildBody(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(s.save),
        ),
      ],
    );
  }
}
