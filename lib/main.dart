import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'models/app_config.dart';
import 'services/adb_service.dart';
import 'services/device_monitor.dart';
import 'services/log_collector.dart';
import 'pages/home_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    final config = await AppConfig.load();
    final adbService = AdbService();

    await adbService.startServer();

    runApp(LogCollectorApp(config: config, adbService: adbService));
  } catch (e, stack) {
    debugPrint('[FATAL] Startup error: $e');
    debugPrint('$stack');
    runApp(MaterialApp(
      home: Scaffold(
        body: Center(child: Text('Startup error: $e')),
      ),
    ));
  }
}

class LogCollectorApp extends StatelessWidget {
  final AppConfig config;
  final AdbService adbService;

  const LogCollectorApp({
    super.key,
    required this.config,
    required this.adbService,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => DeviceMonitor(adbService)..startMonitoring(),
        ),
        ChangeNotifierProvider(
          create: (_) => LogCollectorService(adbService),
        ),
      ],
      child: MaterialApp(
        title: 'RestoSuite Log Collector',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: Colors.blue,
          useMaterial3: true,
          brightness: Brightness.light,
        ),
        home: HomePage(config: config),
      ),
    );
  }
}
