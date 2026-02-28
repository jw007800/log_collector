import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/device_info.dart';
import '../services/device_monitor.dart';

class WizardPage extends StatelessWidget {
  const WizardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Setup Guide'),
        centerTitle: true,
      ),
      body: Consumer<DeviceMonitor>(
        builder: (context, monitor, _) {
          final step = _currentStep(monitor);
          return Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                _buildStepIndicator(step),
                const SizedBox(height: 40),
                Expanded(child: _buildStepContent(context, step, monitor)),
              ],
            ),
          );
        },
      ),
    );
  }

  int _currentStep(DeviceMonitor monitor) {
    if (monitor.devices.isEmpty) return 0;
    if (monitor.status == DeviceStatus.unauthorized) return 1;
    return 2;
  }

  Widget _buildStepIndicator(int currentStep) {
    final steps = ['Connect Device', 'Authorize USB', 'Ready'];
    return Row(
      children: List.generate(steps.length, (i) {
        final isActive = i <= currentStep;
        final isCurrent = i == currentStep;
        return Expanded(
          child: Row(
            children: [
              if (i > 0) Expanded(
                child: Container(
                  height: 2,
                  color: i <= currentStep
                      ? Colors.blue
                      : Colors.grey.shade300,
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isActive ? Colors.blue : Colors.grey.shade300,
                  border: isCurrent
                      ? Border.all(color: Colors.blue.shade700, width: 3)
                      : null,
                ),
                child: Center(
                  child: i < currentStep
                      ? const Icon(Icons.check, color: Colors.white, size: 20)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: isActive ? Colors.white : Colors.grey,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
              if (i < steps.length - 1) Expanded(
                child: Container(
                  height: 2,
                  color: i < currentStep
                      ? Colors.blue
                      : Colors.grey.shade300,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildStepContent(BuildContext context, int step, DeviceMonitor monitor) {
    switch (step) {
      case 0:
        return _buildConnectStep();
      case 1:
        return _buildAuthorizeStep();
      case 2:
        return _buildReadyStep(context);
      default:
        return const SizedBox();
    }
  }

  Widget _buildConnectStep() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.usb, size: 80, color: Colors.grey.shade400),
        const SizedBox(height: 24),
        const Text(
          'Connect your device',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'Please connect the POS terminal to this computer\nusing a USB cable.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.5),
        ),
        const SizedBox(height: 32),
        const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(height: 12),
        Text(
          'Waiting for device...',
          style: TextStyle(color: Colors.grey.shade500),
        ),
      ],
    );
  }

  Widget _buildAuthorizeStep() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.security, size: 80, color: Colors.orange.shade400),
        const SizedBox(height: 24),
        const Text(
          'Authorize USB Debugging',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'A dialog should appear on your device asking:\n"Allow USB debugging?"',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.5),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.touch_app, color: Colors.orange.shade700),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Tap "Always allow from this computer" and then tap "OK"',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        _buildUsbDebugGuide(),
      ],
    );
  }

  Widget _buildUsbDebugGuide() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'If no dialog appears, enable USB Debugging:',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue.shade800),
          ),
          const SizedBox(height: 12),
          _guideStep('1', 'Open Settings on the device'),
          _guideStep('2', 'Go to "About phone" or "About tablet"'),
          _guideStep('3', 'Tap "Build number" 7 times to enable Developer mode'),
          _guideStep('4', 'Go back, open "Developer options"'),
          _guideStep('5', 'Enable "USB debugging"'),
          _guideStep('6', 'Reconnect USB cable'),
        ],
      ),
    );
  }

  Widget _guideStep(String number, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.blue.shade100,
            ),
            child: Center(
              child: Text(number, style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.blue.shade800,
              )),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 14)),
          ),
        ],
      ),
    );
  }

  Widget _buildReadyStep(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.check_circle, size: 80, color: Colors.green.shade400),
        const SizedBox(height: 24),
        const Text(
          'Device Connected!',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'Your device is ready for log collection.',
          style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
          label: const Text('Back to Home'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          ),
        ),
      ],
    );
  }
}
