import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Единая точка определения директории данных приложения.
///
/// Windows: `%LOCALAPPDATA%\Axis` (или `data_config` рядом с exe при `-portable`).
/// Android / другие платформы: `getApplicationSupportDirectory()`.
class AppPaths {
  AppPaths._();

  /// Включается в `main()`, если Windows exe запущен с `-portable` / `--portable`.
  static bool portable = false;

  /// Каноничный флаг портативного режима (пробрасывается при автозапуске и
  /// перезапуске с правами администратора на Windows).
  static const String portableFlag = '-portable';

  static bool isPortableArg(String arg) =>
      arg == '-portable' || arg == '--portable';

  static List<String> get launchArgs =>
      (Platform.isWindows && portable) ? const [portableFlag] : const [];

  /// Директория для хранения конфигов/данных. Создаётся при первом обращении.
  static Future<Directory> dataDir() async {
    final String base;
    if (Platform.isWindows && portable) {
      base = p.join(p.dirname(Platform.resolvedExecutable), 'data_config');
    } else if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
      base = p.join(localAppData, 'Axis');
    } else {
      final supportDir = await getApplicationSupportDirectory();
      base = supportDir.path;
    }
    final dir = Directory(base);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Путь к файлу внутри директории данных.
  static Future<File> file(String name) async {
    final dir = await dataDir();
    return File(p.join(dir.path, name));
  }
}
