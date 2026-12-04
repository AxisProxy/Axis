import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Единая точка определения директории данных приложения на Android.
class AppPaths {
  AppPaths._();

  /// Директория для хранения конфигов и данных Mihomo. Создаётся при первом обращении.
  static Future<Directory> dataDir() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(supportDir.path);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Путь к файлу внутри директории данных.
  static Future<File> file(String name) async {
    final dir = await dataDir();
    return File(p.join(dir.path, name));
  }
}
