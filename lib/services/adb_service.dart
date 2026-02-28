import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/device_info.dart';
import '../models/log_file_info.dart';

class AdbService {
  String? _adbPath;
  bool _adbSearched = false;

  /// 使用专用端口，避免和系统 ADB server 冲突
  static const int _adbPort = 5038;

  Future<String?> get adbPath async {
    if (_adbSearched) return _adbPath;
    _adbPath = await _findAdb();
    _adbSearched = true;
    return _adbPath;
  }

  /// 获取内置 ADB 路径（打包在应用内部）
  String? _getBundledAdbPath() {
    final exe = File(Platform.resolvedExecutable);

    if (Platform.isMacOS) {
      // macOS app bundle: *.app/Contents/MacOS/log_collector
      // 内置 ADB 在:     *.app/Contents/Resources/adb
      final resourcesDir = exe.parent.parent.path + '/Resources';
      return '$resourcesDir/adb';
    }

    if (Platform.isWindows) {
      // Windows: log_collector.exe 同级目录下的 adb/adb.exe
      return '${exe.parent.path}\\adb\\adb.exe';
    }

    return null;
  }

  Future<String?> _findAdb() async {
    final bundled = _getBundledAdbPath();
    if (bundled == null) {
      debugPrint('[ADB] unsupported platform');
      return null;
    }

    final exists = await File(bundled).exists();
    debugPrint('[ADB] bundled adb at $bundled -> exists=$exists');
    if (!exists) {
      debugPrint('[ADB] bundled ADB missing from app package');
      return null;
    }

    return bundled;
  }

  bool get isAdbAvailable => _adbSearched && _adbPath != null;
  String? get adbNotFoundReason =>
      _adbSearched && _adbPath == null ? 'ADB not found. Please install Android SDK Platform Tools.' : null;

  /// 重新搜索 ADB（用于用户安装 ADB 后重试）
  Future<String?> retryFindAdb() async {
    _adbSearched = false;
    _adbPath = null;
    return adbPath;
  }

  Future<ProcessResult> _run(List<String> args, {int timeoutSeconds = 10}) async {
    final adb = await adbPath;
    if (adb == null) {
      throw Exception('ADB not found. Please install Android SDK Platform Tools.');
    }

    // 所有命令前加 -P 端口号，使用专用端口
    final fullArgs = ['-P', '$_adbPort', ...args];
    final process = await Process.start(adb, fullArgs);
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();

    final exitCode = await process.exitCode
        .timeout(Duration(seconds: timeoutSeconds), onTimeout: () {
      debugPrint('[ADB] timeout after ${timeoutSeconds}s, killing: adb ${args.join(' ')}');
      process.kill(ProcessSignal.sigkill);
      return -1;
    });

    final stdout = await stdoutFuture.timeout(
      const Duration(seconds: 2), onTimeout: () => '');
    final stderr = await stderrFuture.timeout(
      const Duration(seconds: 2), onTimeout: () => '');
    return ProcessResult(process.pid, exitCode, stdout, stderr);
  }

  Future<List<DeviceInfo>> getDevices() async {
    try {
      final adb = await adbPath;
      if (adb == null) return [];

      final result = await _run(['devices', '-l'], timeoutSeconds: 5);
      if (result.exitCode != 0) return [];

      final lines = (result.stdout as String).split('\n');
      final devices = <DeviceInfo>[];

      for (final line in lines) {
        if (line.startsWith('List of') || line.trim().isEmpty) continue;

        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length < 2) continue;

        final id = parts[0];
        final statusStr = parts[1];

        DeviceStatus status;
        if (statusStr == 'device') {
          status = DeviceStatus.connected;
        } else if (statusStr == 'unauthorized') {
          status = DeviceStatus.unauthorized;
        } else {
          continue;
        }

        String? model;
        String? product;
        for (final part in parts.skip(2)) {
          if (part.startsWith('model:')) {
            model = part.substring(6);
          } else if (part.startsWith('product:')) {
            product = part.substring(8);
          }
        }

        devices.add(DeviceInfo(
          id: id,
          model: model,
          product: product,
          status: status,
        ));
      }

      return devices;
    } catch (e) {
      return [];
    }
  }

  Future<List<LogFileInfo>> listLogFiles(String deviceId, String packageName, String logPath) async {
    try {
      // Step 1: 用原始 find 获取文件路径列表（可靠）
      final findResult = await _run([
        '-s', deviceId,
        'shell', 'run-as', packageName,
        'find', logPath, '-name', '*.log', '-type', 'f',
      ]);

      if (findResult.exitCode != 0) return [];

      final paths = (findResult.stdout as String)
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && l.endsWith('.log'))
          .toList();

      if (paths.isEmpty) return [];

      // Step 2: 用 ls -laR 获取目录下文件的修改日期
      final dateMap = await _getFileDates(deviceId, packageName, logPath);

      // Step 3: 组装结果
      final files = <LogFileInfo>[];
      for (final path in paths) {
        final fileName = path.split('/').last;
        // 优先从 ls 结果获取日期，其次从文件名解析
        final date = dateMap[fileName] ?? _parseDateFromFileName(fileName);

        files.add(LogFileInfo(
          remotePath: path,
          fileName: fileName,
          modifiedDate: date,
        ));
      }

      files.sort((a, b) => a.remotePath.compareTo(b.remotePath));
      return files;
    } catch (e) {
      debugPrint('[ADB] listLogFiles error: $e');
      return [];
    }
  }

  /// 通过 ls -laR 获取目录下文件的修改日期，返回 {文件名: 日期} 映射
  Future<Map<String, DateTime>> _getFileDates(String deviceId, String packageName, String logPath) async {
    final dateMap = <String, DateTime>{};
    try {
      final lsResult = await _run([
        '-s', deviceId,
        'shell', 'run-as', packageName,
        'ls', '-laR', logPath,
      ]);
      if (lsResult.exitCode != 0) return dateMap;

      for (final line in (lsResult.stdout as String).split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.contains('.log')) continue;

        // ls -la 格式: -rw-rw---- 1 u0_a204 u0_a204 18651 2026-02-28 08:30 filename.log
        // 匹配日期和行末的文件名
        final dateMatch = RegExp(r'(\d{4}-\d{2}-\d{2})\s+\d{2}:\d{2}\s+(.+)$').firstMatch(trimmed);
        if (dateMatch != null) {
          final dateStr = dateMatch.group(1)!;
          final fileName = dateMatch.group(2)!.trim();
          if (fileName.endsWith('.log')) {
            try {
              dateMap[fileName] = DateTime.parse(dateStr);
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return dateMap;
  }

  /// 从文件名中解析日期（支持 YYYY-MM-DD、YYYYMMDD 格式）
  DateTime? _parseDateFromFileName(String fileName) {
    // YYYY-MM-DD
    final match1 = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(fileName);
    if (match1 != null) {
      try {
        return DateTime(
          int.parse(match1.group(1)!),
          int.parse(match1.group(2)!),
          int.parse(match1.group(3)!),
        );
      } catch (_) {}
    }
    // YYYYMMDD
    final match2 = RegExp(r'(\d{4})(\d{2})(\d{2})').firstMatch(fileName);
    if (match2 != null) {
      try {
        final y = int.parse(match2.group(1)!);
        final m = int.parse(match2.group(2)!);
        final d = int.parse(match2.group(3)!);
        if (y > 2000 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
          return DateTime(y, m, d);
        }
      } catch (_) {}
    }
    return null;
  }

  Future<bool> pullFile(String deviceId, String packageName, String remotePath, String localPath) async {
    try {
      final localFile = File(localPath);
      await localFile.parent.create(recursive: true);

      final result = await _run([
        '-s', deviceId,
        'shell', 'run-as', packageName,
        'cat', remotePath,
      ], timeoutSeconds: 60);

      if (result.exitCode != 0) return false;

      final content = result.stdout as String;
      await localFile.writeAsString(content);
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<String?> getDeviceModel(String deviceId) async {
    try {
      final result = await _run(['-s', deviceId, 'shell', 'getprop', 'ro.product.model']);
      if (result.exitCode == 0) return (result.stdout as String).trim();
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<bool> testRunAs(String deviceId, String packageName) async {
    try {
      final result = await _run(['-s', deviceId, 'shell', 'run-as', packageName, 'ls']);
      return result.exitCode == 0;
    } catch (e) {
      return false;
    }
  }

  Future<void> startServer() async {
    try {
      await _run(['kill-server'], timeoutSeconds: 5);
    } catch (_) {}
    try {
      await _run(['start-server'], timeoutSeconds: 10);
    } catch (_) {}
  }
}
