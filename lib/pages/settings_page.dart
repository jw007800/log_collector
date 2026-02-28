import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../models/app_config.dart';

class SettingsPage extends StatefulWidget {
  final AppConfig config;
  const SettingsPage({super.key, required this.config});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController _outputDirController;
  late String _selectedPackageName;
  late TextEditingController _logPathController;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _outputDirController = TextEditingController(text: widget.config.outputDir);
    _selectedPackageName = AppConfig.packageOptions.contains(widget.config.packageName)
        ? widget.config.packageName
        : AppConfig.defaultPackageName;
    _logPathController = TextEditingController(text: widget.config.logPath);
  }

  @override
  void dispose() {
    _outputDirController.dispose();
    _logPathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSection(
              title: 'Output Directory',
              subtitle: 'Where collected logs will be saved',
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _outputDirController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        hintText: 'Select output directory',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    onPressed: _pickOutputDir,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Browse'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _buildSection(
              title: 'Target Package Name',
              subtitle: '选择设备上安装的点菜宝版本',
              child: DropdownButtonFormField<String>(
                value: _selectedPackageName,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                ),
                items: List.generate(AppConfig.packageOptions.length, (i) {
                  return DropdownMenuItem(
                    value: AppConfig.packageOptions[i],
                    child: Text('${AppConfig.packageLabels[i]}  (${AppConfig.packageOptions[i]})'),
                  );
                }),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedPackageName = value);
                  }
                },
              ),
            ),
            const SizedBox(height: 28),
            _buildSection(
              title: 'Log Path (on device)',
              subtitle: 'Relative path inside the app data directory',
              child: TextField(
                controller: _logPathController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'app_flutter/resto-log-sdk/pos-handheld',
                ),
              ),
            ),
            const SizedBox(height: 32),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Save Settings'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                  ),
                ),
                const SizedBox(width: 16),
                OutlinedButton(
                  onPressed: _resetDefaults,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                  ),
                  child: const Text('Reset to Defaults'),
                ),
                if (_saved) ...[
                  const SizedBox(width: 16),
                  const Icon(Icons.check, color: Colors.green),
                  const SizedBox(width: 4),
                  const Text('Saved!', style: TextStyle(color: Colors.green)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        const SizedBox(height: 12),
        child,
      ],
    );
  }

  Future<void> _pickOutputDir() async {
    final result = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Output Directory',
    );
    if (result != null) {
      setState(() {
        _outputDirController.text = result;
      });
    }
  }

  Future<void> _save() async {
    widget.config.outputDir = _outputDirController.text;
    widget.config.packageName = _selectedPackageName;
    widget.config.logPath = _logPathController.text;
    await widget.config.save();
    setState(() => _saved = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  void _resetDefaults() {
    setState(() {
      _selectedPackageName = AppConfig.defaultPackageName;
      _logPathController.text = AppConfig.defaultLogPath;
    });
  }
}
