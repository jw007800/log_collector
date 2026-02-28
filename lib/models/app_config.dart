import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  static const _keyOutputDir = 'output_dir';
  static const _keyPackageName = 'package_name';
  static const _keyLogPath = 'log_path';

  static const packageOptions = [
    'ai.restosuite.pos.handled.adyen',
    'ai.restosuite.pos.handled',
  ];
  static const packageLabels = [
    '点菜宝 (Adyen)',
    '点菜宝 (标准版)',
  ];
  static const defaultPackageName = 'ai.restosuite.pos.handled.adyen';
  static const defaultLogPath = 'app_flutter/resto-log-sdk/pos-handheld';

  String outputDir;
  String packageName;
  String logPath;

  AppConfig({
    required this.outputDir,
    required this.packageName,
    required this.logPath,
  });

  static Future<String> _defaultOutputDir() async {
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      return '$home/Desktop/RestoSuite-Logs';
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '';
      return '$home\\Desktop\\RestoSuite-Logs';
    }
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/RestoSuite-Logs';
  }

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final defaultDir = await _defaultOutputDir();
    return AppConfig(
      outputDir: prefs.getString(_keyOutputDir) ?? defaultDir,
      packageName: prefs.getString(_keyPackageName) ?? defaultPackageName,
      logPath: prefs.getString(_keyLogPath) ?? defaultLogPath,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyOutputDir, outputDir);
    await prefs.setString(_keyPackageName, packageName);
    await prefs.setString(_keyLogPath, logPath);
  }
}
