import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/log_file_info.dart';
import 'adb_service.dart';

class CollectionProgress {
  final String status;
  final double progress;
  final String? currentFile;

  CollectionProgress(this.status, this.progress, {this.currentFile});
}

class CollectionResult {
  final bool success;
  final String? zipPath;
  final int fileCount;
  final int totalFileCount;
  final String? error;

  CollectionResult({
    required this.success,
    this.zipPath,
    this.fileCount = 0,
    this.totalFileCount = 0,
    this.error,
  });
}

class LogCollectorService extends ChangeNotifier {
  final AdbService _adbService;

  bool isCollecting = false;
  CollectionProgress? currentProgress;
  CollectionResult? lastResult;

  /// 上次扫描到的所有日志文件（用于 UI 展示可选日期）
  List<LogFileInfo> lastScannedFiles = [];

  /// 可选的日期列表（从扫描结果中提取）
  List<DateTime> get availableDates {
    final dates = <DateTime>{};
    for (final f in lastScannedFiles) {
      if (f.modifiedDate != null) {
        dates.add(DateTime(f.modifiedDate!.year, f.modifiedDate!.month, f.modifiedDate!.day));
      }
    }
    final sorted = dates.toList()..sort((a, b) => b.compareTo(a));
    return sorted;
  }

  LogCollectorService(this._adbService);

  /// 扫描设备上的日志文件，返回可选日期列表
  Future<List<DateTime>> scanLogFiles({
    required String deviceId,
    required String packageName,
    required String logPath,
  }) async {
    lastScannedFiles = await _adbService.listLogFiles(deviceId, packageName, logPath);
    notifyListeners();
    return availableDates;
  }

  Future<CollectionResult> collect({
    required String deviceId,
    required String packageName,
    required String logPath,
    required String outputDir,
    DateTime? filterDate,
  }) async {
    isCollecting = true;
    lastResult = null;
    _updateProgress('Checking device access...', 0.05);

    try {
      final canAccess = await _adbService.testRunAs(deviceId, packageName);
      if (!canAccess) {
        return _finish(CollectionResult(
          success: false,
          error: 'Cannot access app data. The app may not be installed or debuggable.',
        ));
      }

      _updateProgress('Listing log files...', 0.1);
      final allFiles = await _adbService.listLogFiles(deviceId, packageName, logPath);
      lastScannedFiles = allFiles;

      if (allFiles.isEmpty) {
        return _finish(CollectionResult(
          success: false,
          error: 'No log files found on device.',
        ));
      }

      // 按日期筛选
      final files = filterDate != null
          ? allFiles.where((f) {
              if (f.modifiedDate == null) return false;
              return f.modifiedDate!.year == filterDate.year &&
                  f.modifiedDate!.month == filterDate.month &&
                  f.modifiedDate!.day == filterDate.day;
            }).toList()
          : allFiles;

      if (files.isEmpty) {
        final dateStr = filterDate != null
            ? '${filterDate.year}-${filterDate.month.toString().padLeft(2, '0')}-${filterDate.day.toString().padLeft(2, '0')}'
            : '';
        return _finish(CollectionResult(
          success: false,
          totalFileCount: allFiles.length,
          error: 'No log files found for $dateStr. Total ${allFiles.length} files on device.',
        ));
      }

      _updateProgress('Found ${files.length} log files', 0.15);

      final tempDir = await Directory.systemTemp.createTemp('log_collector_');
      final pulledFiles = <File>[];

      for (var i = 0; i < files.length; i++) {
        final fileInfo = files[i];
        final localPath = p.join(tempDir.path, fileInfo.fileName);

        _updateProgress(
          'Pulling file ${i + 1}/${files.length}',
          0.15 + (0.7 * (i / files.length)),
          currentFile: fileInfo.fileName,
        );

        final success = await _adbService.pullFile(deviceId, packageName, fileInfo.remotePath, localPath);
        if (success) {
          pulledFiles.add(File(localPath));
        }
      }

      if (pulledFiles.isEmpty) {
        await tempDir.delete(recursive: true);
        return _finish(CollectionResult(
          success: false,
          error: 'Failed to pull any log files.',
        ));
      }

      _updateProgress('Packaging logs...', 0.9);

      final model = await _adbService.getDeviceModel(deviceId) ?? 'device';
      final now = DateTime.now();
      final timestamp = '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

      String zipName;
      if (filterDate != null) {
        final logDate = '${filterDate.year}-${filterDate.month.toString().padLeft(2, '0')}-${filterDate.day.toString().padLeft(2, '0')}';
        zipName = '${model}_${logDate}_logs_$timestamp.zip';
      } else {
        final opDate = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        zipName = '${model}_${opDate}_all_logs_$timestamp.zip';
      }

      await Directory(outputDir).create(recursive: true);
      final zipPath = p.join(outputDir, zipName);

      await _createZip(pulledFiles, zipPath);

      await tempDir.delete(recursive: true);

      _updateProgress('Done!', 1.0);

      return _finish(CollectionResult(
        success: true,
        zipPath: zipPath,
        fileCount: pulledFiles.length,
        totalFileCount: allFiles.length,
      ));
    } catch (e) {
      return _finish(CollectionResult(
        success: false,
        error: e.toString(),
      ));
    }
  }

  Future<void> _createZip(List<File> files, String outputPath) async {
    final archive = Archive();

    for (final file in files) {
      final bytes = await file.readAsBytes();
      archive.addFile(ArchiveFile(
        p.basename(file.path),
        bytes.length,
        bytes,
      ));
    }

    final zipData = ZipEncoder().encode(archive);
    await File(outputPath).writeAsBytes(zipData);
  }

  void _updateProgress(String status, double progress, {String? currentFile}) {
    currentProgress = CollectionProgress(status, progress, currentFile: currentFile);
    notifyListeners();
  }

  void clearResult() {
    lastResult = null;
    currentProgress = null;
    notifyListeners();
  }

  void resetScanState() {
    lastScannedFiles = [];
    lastResult = null;
    currentProgress = null;
    notifyListeners();
  }

  CollectionResult _finish(CollectionResult result) {
    isCollecting = false;
    lastResult = result;
    notifyListeners();
    return result;
  }
}
