import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../models/app_config.dart';
import '../models/device_info.dart';
import '../services/device_monitor.dart';
import '../services/log_collector.dart';
import 'wizard_page.dart';
import 'settings_page.dart';
import 'log_analysis_page.dart';

class HomePage extends StatefulWidget {
  final AppConfig config;
  const HomePage({super.key, required this.config});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  DateTime? _selectedDate;
  bool _isScanning = false;
  String? _lastDeviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: Consumer2<DeviceMonitor, LogCollectorService>(
              builder: (context, monitor, collector, _) {
                if (collector.isCollecting) {
                  return _buildCollecting(collector);
                }
                if (collector.lastResult != null) {
                  return _buildResult(collector);
                }
                return _buildMain(monitor, collector);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2)),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.description_outlined, color: Colors.blue, size: 28),
          const SizedBox(width: 12),
          const Text(
            'RestoSuite Log Collector',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SettingsPage(config: widget.config)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMain(DeviceMonitor monitor, LogCollectorService collector) {
    final currentDeviceId = monitor.selectedDevice?.id;
    if (currentDeviceId != _lastDeviceId) {
      _lastDeviceId = currentDeviceId;
      _selectedDate = null;
      if (collector.lastScannedFiles.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          collector.resetScanState();
        });
      }
    }

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          _buildDeviceStatus(monitor),
          const Spacer(),
          _buildImportRow(),
          const SizedBox(height: 16),
          if (monitor.status == DeviceStatus.connected)
            _buildCollectButton(monitor, collector),
          if (monitor.status == DeviceStatus.disconnected)
            _buildNoDeviceHint(),
          if (monitor.status == DeviceStatus.unauthorized)
            _buildUnauthorizedHint(),
          const Spacer(),
          _buildOutputInfo(),
        ],
      ),
    );
  }

  Widget _buildDeviceStatus(DeviceMonitor monitor) {
    final color = switch (monitor.status) {
      DeviceStatus.connected => Colors.green,
      DeviceStatus.unauthorized => Colors.orange,
      DeviceStatus.disconnected => Colors.grey,
    };
    final icon = switch (monitor.status) {
      DeviceStatus.connected => Icons.check_circle,
      DeviceStatus.unauthorized => Icons.warning_amber_rounded,
      DeviceStatus.disconnected => Icons.usb_off,
    };
    final label = switch (monitor.status) {
      DeviceStatus.connected => 'Connected',
      DeviceStatus.unauthorized => 'Unauthorized',
      DeviceStatus.disconnected => 'No Device',
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 40),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                )),
                if (monitor.selectedDevice != null)
                  Text(
                    '${monitor.selectedDevice!.displayName} (${monitor.selectedDevice!.id})',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                if (monitor.devices.length > 1)
                  Text(
                    '${monitor.devices.length} devices found',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (monitor.status != DeviceStatus.connected)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }

  Widget _buildCollectButton(DeviceMonitor monitor, LogCollectorService collector) {
    final dates = collector.availableDates;
    final hasScanned = collector.lastScannedFiles.isNotEmpty;

    return Column(
      children: [
        // 日期选择区
        if (hasScanned && dates.isNotEmpty) ...[
          _buildDateSelector(dates),
          const SizedBox(height: 20),
        ],
        // 扫描 / 收集按钮
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!hasScanned || dates.isEmpty) ...[
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _isScanning
                      ? null
                      : () => _scanFiles(monitor, collector),
                  icon: _isScanning
                      ? const SizedBox(
                          width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search, size: 20),
                  label: Text(_isScanning ? 'Scanning...' : 'Scan Logs'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 16),
            ],
            if (hasScanned && dates.isNotEmpty) ...[
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _isScanning
                      ? null
                      : () => _scanFiles(monitor, collector),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Rescan'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: (hasScanned && dates.isNotEmpty)
                    ? () => _startCollection(monitor, collector)
                    : null,
                icon: const Icon(Icons.download, size: 20),
                label: Text(
                  _selectedDate != null
                      ? 'Collect ${_formatDate(_selectedDate!)}'
                      : 'Collect All',
                  style: const TextStyle(fontSize: 15),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          hasScanned
              ? '${collector.lastScannedFiles.length} files on device, ${_selectedDate != null ? "filtering by ${_formatDate(_selectedDate!)}" : "collecting all"}'
              : 'Tap "Scan Logs" to see available dates',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
        ),
      ],
    );
  }

  Widget _buildDateSelector(List<DateTime> dates) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_today, size: 16, color: Colors.blue.shade700),
              const SizedBox(width: 8),
              Text(
                'Select Date',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.blue.shade700,
                ),
              ),
              const Spacer(),
              if (_selectedDate != null)
                TextButton(
                  onPressed: () => setState(() => _selectedDate = null),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Clear', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: dates.map((date) {
              final isSelected = _selectedDate != null &&
                  _selectedDate!.year == date.year &&
                  _selectedDate!.month == date.month &&
                  _selectedDate!.day == date.day;
              final isToday = _isToday(date);

              return ChoiceChip(
                label: Text(
                  '${_formatDate(date)}${isToday ? " (Today)" : ""}',
                  style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : null),
                ),
                selected: isSelected,
                onSelected: (_) => setState(() {
                  _selectedDate = isSelected ? null : date;
                }),
                selectedColor: Colors.blue,
                backgroundColor: Colors.grey.shade100,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildImportRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        OutlinedButton.icon(
          onPressed: _importAndAnalyze,
          icon: const Icon(Icons.file_open_outlined, size: 18),
          label: const Text('Import Logs'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      ],
    );
  }

  Future<void> _importAndAnalyze() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      dialogTitle: 'Select Log ZIP File',
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.single.path;
    if (path == null || !mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LogAnalysisPage(logPath: path)),
    );
  }

  Future<void> _scanFiles(DeviceMonitor monitor, LogCollectorService collector) async {
    final device = monitor.selectedDevice;
    if (device == null) return;

    setState(() => _isScanning = true);
    try {
      await collector.scanLogFiles(
        deviceId: device.id,
        packageName: widget.config.packageName,
        logPath: widget.config.logPath,
      );
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  String _formatDate(DateTime date) {
    return '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  bool _isToday(DateTime date) {
    final now = DateTime.now();
    return date.year == now.year && date.month == now.month && date.day == now.day;
  }

  Widget _buildNoDeviceHint() {
    return Column(
      children: [
        Icon(Icons.usb, size: 64, color: Colors.grey.shade300),
        const SizedBox(height: 16),
        Text(
          'Connect a device via USB to get started',
          style: TextStyle(fontSize: 16, color: Colors.grey.shade500),
        ),
      ],
    );
  }

  Widget _buildUnauthorizedHint() {
    return Column(
      children: [
        Icon(Icons.lock_open, size: 64, color: Colors.orange.shade300),
        const SizedBox(height: 16),
        const Text(
          'USB debugging needs to be authorized',
          style: TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const WizardPage()),
          ),
          icon: const Icon(Icons.help_outline),
          label: const Text('Open Setup Guide'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          ),
        ),
      ],
    );
  }

  Widget _buildOutputInfo() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.folder_outlined, size: 18, color: Colors.grey.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Output: ${widget.config.outputDir}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollecting(LogCollectorService collector) {
    final progress = collector.currentProgress;
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 80,
            height: 80,
            child: CircularProgressIndicator(
              value: progress?.progress,
              strokeWidth: 6,
              backgroundColor: Colors.grey.shade200,
            ),
          ),
          const SizedBox(height: 32),
          Text(
            progress?.status ?? 'Collecting...',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
          ),
          if (progress?.currentFile != null) ...[
            const SizedBox(height: 8),
            Text(
              progress!.currentFile!,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
          ],
          const SizedBox(height: 24),
          if (progress != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.progress,
                minHeight: 6,
                backgroundColor: Colors.grey.shade200,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '${(progress?.progress ?? 0) * 100 ~/ 1}%',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(LogCollectorService collector) {
    final result = collector.lastResult!;
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            result.success ? Icons.check_circle : Icons.error,
            size: 72,
            color: result.success ? Colors.green : Colors.red,
          ),
          const SizedBox(height: 24),
          Text(
            result.success ? 'Logs Collected Successfully!' : 'Collection Failed',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: result.success ? Colors.green.shade700 : Colors.red.shade700,
            ),
          ),
          const SizedBox(height: 12),
          if (result.success) ...[
            Text(
              '${result.fileCount} log files packaged',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                result.zipPath ?? '',
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              ),
            ),
          ] else ...[
            Text(
              result.error ?? 'Unknown error',
              style: TextStyle(fontSize: 14, color: Colors.red.shade600),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (result.success) ...[
                FilledButton.icon(
                  onPressed: () => _openOutputFolder(result.zipPath),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Open Folder'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonalIcon(
                  onPressed: () => _analyzeCollectedLogs(result.zipPath),
                  icon: const Icon(Icons.analytics_outlined),
                  label: const Text('Analyze Logs'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => collector.clearResult(),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _startCollection(DeviceMonitor monitor, LogCollectorService collector) async {
    final device = monitor.selectedDevice;
    if (device == null) return;

    await collector.collect(
      deviceId: device.id,
      packageName: widget.config.packageName,
      logPath: widget.config.logPath,
      outputDir: widget.config.outputDir,
      filterDate: _selectedDate,
    );
  }

  void _analyzeCollectedLogs(String? zipPath) {
    if (zipPath == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LogAnalysisPage(logPath: zipPath)),
    );
  }

  Future<void> _openOutputFolder(String? zipPath) async {
    if (zipPath == null) return;
    final file = File(zipPath);
    final dir = file.parent;
    if (Platform.isMacOS) {
      Process.run('open', [dir.path]);
    } else if (Platform.isWindows) {
      Process.run('explorer', [dir.path]);
    }
  }
}

