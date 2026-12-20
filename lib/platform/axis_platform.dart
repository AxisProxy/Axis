import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'android_platform.dart';
import 'windows_platform.dart';

class SplitTunnelEntry {
  final String id;
  final String name;
  final bool isSystem;
  final Uint8List? icon;

  const SplitTunnelEntry({
    required this.id,
    required this.name,
    this.isSystem = false,
    this.icon,
  });
}

/// Платформенный адаптер, изолирующий специфику Windows и Android
/// от общего ядра Mihomo и интерфейса Material 3 Expressive.
abstract class AxisPlatform {
  static AxisPlatform? _instance;

  static AxisPlatform get instance =>
      _instance ??= Platform.isWindows ? WindowsAxisPlatform() : AndroidAxisPlatform();

  /// Возможности платформы (capabilities) для адаптации UI без проверок ОС.
  bool get supportsProxyModes;
  bool get supportsSystemService;
  bool get supportsSystemTray;
  bool get supportsAutoStart;
  bool get supportsStartMinimized;
  bool get supportsSelfUpdate;
  bool get supportsWindowControls;

  /// Системный акцент: DWM на Windows, Monet (Android 12+) на Android.
  Future<Color?> getSystemAccentColor();

  /// Поиск бинарника ядра (`mihomo.exe` или `libmihomo.so`).
  Future<String?> resolveMihomoBinaryPath(String dataDir);

  /// Запуск процесса Mihomo (или через Windows-службу AxisService).
  Future<bool> startCoreProcess({
    required String mihomoPath,
    required String dataDir,
    required String configPath,
    required Future<bool> Function() waitForReady,
    required void Function(int exitCode) onUnexpectedExit,
    void Function(String line)? onStdout,
    void Function(String line)? onStderr,
  });

  /// Принудительная остановка процесса ядра.
  Future<void> stopCoreProcess();

  /// Запущено ли ядро сейчас.
  bool get isCoreRunning;

  /// Действия после старта ядра (системный прокси на Windows, VpnService на Android).
  Future<bool> onAfterCoreStarted(String mode, {int mixedPort = 2080});

  /// Действия при остановке ядра (сброс системного прокси или остановка VpnService).
  Future<void> onAfterCoreStopped();

  /// Жив ли туннель/VPN на уровне ОС.
  Future<bool> isVpnOrCoreAlive() async => isCoreRunning;

  /// Время запуска активного подключения (если известно на уровне ОС/сервиса).
  Future<DateTime?> getConnectedSince() async => null;

  /// Обновляет имя активного сервера (например, в уведомлении Android VPN).
  Future<void> updateActiveServer(String? serverName) async {}

  /// Поддерживает ли платформа ручной ввод имени процесса (Windows).
  bool get supportsSplitTunnelManualAdd => false;

  /// Поддерживает ли платформа встроенный сканер QR-кодов.
  bool get supportsQrScanner => false;

  /// Открывает сканер QR-кода и возвращает распознанную строку (или null).
  Future<String?> scanQrCode() async => null;

  /// Сохраняет текстовый файл резервной копии через системный диалог.
  Future<bool> saveBackupFile({
    required String suggestedName,
    required String content,
  }) async =>
      false;

  /// Открывает системный диалог выбора файла резервной копии и возвращает содержимое.
  Future<String?> pickBackupFile() async => null;

  /// Открывает системный диалог выбора локального YAML-профиля.
  Future<String?> pickYamlFile() async => null;

  /// Поддерживает ли платформа открытие папки с данными приложения.
  bool get supportsOpenDataFolder => false;

  /// Открывает папку с данными приложения в системном проводнике.
  Future<bool> openDataFolder(String path) async => false;

  /// Список установленных приложений (Android) или запущенных процессов (Windows).
  Future<List<SplitTunnelEntry>> listSplitTunnelEntries() async => const [];

  /// Синхронизирует настройки Split Tunneling с нативным сервисом (Android).
  Future<void> updateSplitTunnelConfig(String mode, List<String> items) async {}

  /// Очистка зависшего системного прокси при старте (Windows).
  Future<void> cleanupStaleProxy(
    Future<bool> Function() isPortOpen, {
    int mixedPort = 2080,
  }) async {}

  /// Служба Windows (`AxisService`).
  Future<bool> isServiceAvailable() async => true;
  Future<bool> isServiceInstalled() async => false;
  Future<bool> installAndStartService({
    void Function(String step, double progress)? onProgress,
  }) async =>
      false;
  Future<bool> uninstallService() async => false;
  Future<bool> isRunningAsAdmin() async => true;
  Future<void> setAutoStart(bool enabled) async {}

  /// Аргументы для `ping` на текущей ОС.
  List<String> pingArgs(String host);
}
