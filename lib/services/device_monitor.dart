import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/device_info.dart';
import 'adb_service.dart';

class DeviceMonitor extends ChangeNotifier {
  final AdbService _adbService;
  Timer? _timer;
  bool _polling = false;

  List<DeviceInfo> devices = [];
  DeviceInfo? selectedDevice;
  bool isMonitoring = false;
  String? error;

  DeviceMonitor(this._adbService);

  DeviceStatus get status {
    if (selectedDevice != null) return selectedDevice!.status;
    if (devices.isEmpty) return DeviceStatus.disconnected;
    return devices.first.status;
  }

  void startMonitoring({Duration interval = const Duration(seconds: 2)}) {
    if (isMonitoring) return;
    isMonitoring = true;
    _poll();
    _timer = Timer.periodic(interval, (_) => _poll());
    notifyListeners();
  }

  void stopMonitoring() {
    _timer?.cancel();
    _timer = null;
    isMonitoring = false;
    notifyListeners();
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final newDevices = await _adbService.getDevices();
      error = null;

      // 先比较再更新，否则 _hasChanged 会比较相同的列表
      final listChanged = _hasChanged(newDevices);
      final oldSelectedId = selectedDevice?.id;

      devices = newDevices;

      if (selectedDevice != null) {
        final stillExists = devices.any((d) => d.id == selectedDevice!.id);
        if (!stillExists) {
          selectedDevice = null;
        } else {
          selectedDevice = devices.firstWhere((d) => d.id == selectedDevice!.id);
        }
      }

      if (selectedDevice == null && devices.isNotEmpty) {
        selectedDevice = devices.first;
      }

      final selectionChanged = oldSelectedId != selectedDevice?.id;
      if (listChanged || selectionChanged) {
        debugPrint('[DeviceMonitor] devices: ${newDevices.map((d) => '${d.displayName}(${d.id})').join(', ')}');
        debugPrint('[DeviceMonitor] selected: ${selectedDevice?.displayName}(${selectedDevice?.id})');
        notifyListeners();
      }
    } catch (e) {
      if (error != e.toString()) {
        error = e.toString();
        notifyListeners();
      }
    } finally {
      _polling = false;
    }
  }

  bool _hasChanged(List<DeviceInfo> newDevices) {
    if (newDevices.length != devices.length) return true;
    for (var i = 0; i < newDevices.length; i++) {
      if (newDevices[i].id != devices[i].id ||
          newDevices[i].status != devices[i].status ||
          newDevices[i].model != devices[i].model ||
          newDevices[i].product != devices[i].product) {
        return true;
      }
    }
    return false;
  }

  void selectDevice(DeviceInfo device) {
    selectedDevice = device;
    notifyListeners();
  }

  @override
  void dispose() {
    stopMonitoring();
    super.dispose();
  }
}
