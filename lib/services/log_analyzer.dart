import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import '../models/payment_event.dart';

class LogAnalyzer {
  static const _paymentApiPaths = [
    '/payment/terminal/detail',
    '/shop/payment/list',
    '/order/payment/charge',
    '/order/payment/preAuth/callback',
    '/order/payment/preAuth/adjust',
    '/order/payment/capture',
    '/order/submit',
    '/order/split/get',
    '/order/close',
  ];

  static final _httpResponseRegex = RegExp(
    r'rs-http\s+\d+:\s*response:\s*\{(.+)\}$',
  );

  static final _httpRequestRegex = RegExp(
    r'rs-http\s+\d+:\s*request:\s*url:(.+)',
  );

  static final _adyenSdkRegex = RegExp(
    r'(预授权|TapToPay|Adyen\s*SDK).*?[：:]\s*\{(.+)\}$',
  );

  static final _payLogicRegex = RegExp(
    r'PayLogic.*?单号=(.+?)\s+localOrderId=(\S+).*?关单=(true|false).*?平账=(true|false)',
  );

  /// Analyze a ZIP file, returns list of OrderTimelines
  Future<List<OrderTimeline>> analyzeZip(String zipPath) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final allEvents = <PaymentEvent>[];

    for (final file in archive) {
      if (!file.isFile || !file.name.endsWith('.log')) continue;
      final content = utf8.decode(file.content as List<int>, allowMalformed: true);
      final events = _parseLogContent(content, file.name);
      allEvents.addAll(events);
    }

    return _buildTimelines(allEvents);
  }

  /// Analyze a directory of .log files
  Future<List<OrderTimeline>> analyzeDirectory(String dirPath) async {
    final dir = Directory(dirPath);
    final allEvents = <PaymentEvent>[];

    await for (final entity in dir.list(recursive: true)) {
      if (entity is File && entity.path.endsWith('.log')) {
        try {
          final content = await entity.readAsString();
          final fileName = entity.uri.pathSegments.last;
          final events = _parseLogContent(content, fileName);
          allEvents.addAll(events);
        } catch (e) {
          debugPrint('[LogAnalyzer] Failed to read ${entity.path}: $e');
        }
      }
    }

    return _buildTimelines(allEvents);
  }

  /// Analyze log files from a given path (ZIP or directory)
  Future<List<OrderTimeline>> analyze(String path) async {
    if (path.toLowerCase().endsWith('.zip')) {
      return analyzeZip(path);
    }
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.directory) {
      return analyzeDirectory(path);
    }
    if (type == FileSystemEntityType.file && path.endsWith('.log')) {
      final content = await File(path).readAsString();
      final events = _parseLogContent(content, path.split('/').last);
      return _buildTimelines(events);
    }
    return [];
  }

  List<PaymentEvent> _parseLogContent(String content, String fileName) {
    final events = <PaymentEvent>[];
    final lines = content.split('\n');

    for (final line in lines) {
      if (line.trim().isEmpty) continue;

      final event = _tryParsePaymentEvent(line, fileName);
      if (event != null) {
        events.add(event);
      }
    }

    return events;
  }

  PaymentEvent? _tryParsePaymentEvent(String line, String fileName) {
    // Parse Adyen SDK return
    final adyenMatch = _adyenSdkRegex.firstMatch(line);
    if (adyenMatch != null) {
      final timestamp = _extractTimestamp(line);
      if (timestamp == null) return null;

      final dataStr = adyenMatch.group(2) ?? '';
      String? transactionId;
      String? acquirerResponseCode;
      String? cardSummary;
      String? pspReference;

      final txMatch = RegExp(r'transactionID:\s*(\S+)').firstMatch(dataStr);
      transactionId = txMatch?.group(1)?.replaceAll(',', '');

      final respMatch = RegExp(r'acquirerResponseCode=(\w+)').firstMatch(dataStr);
      acquirerResponseCode = respMatch?.group(1);

      final cardMatch = RegExp(r'cardSummary=(\d+)').firstMatch(dataStr);
      cardSummary = cardMatch?.group(1);

      final pspMatch = RegExp(r'pspReference=(\S+?)(&|$|\s|,)').firstMatch(dataStr);
      pspReference = pspMatch?.group(1);

      return PaymentEvent(
        localOrderId: _extractOrderIdFromContext(line) ?? 'unknown',
        timestamp: timestamp,
        eventType: 'Adyen SDK Response',
        apiPath: 'adyen_sdk',
        transactionId: transactionId,
        acquirerResponseCode: acquirerResponseCode,
        cardSummary: cardSummary,
        pspReference: pspReference,
        rawLine: line,
      );
    }

    // Parse PayLogic order detail
    final payLogicMatch = _payLogicRegex.firstMatch(line);
    if (payLogicMatch != null) {
      final timestamp = _extractTimestamp(line);
      if (timestamp == null) return null;

      return PaymentEvent(
        localOrderId: payLogicMatch.group(2) ?? 'unknown',
        timestamp: timestamp,
        eventType: 'Order Detail',
        apiPath: 'pay_logic',
        tableInfo: payLogicMatch.group(1),
        status: payLogicMatch.group(4) == 'true' ? '已平账' : '未平账',
        rawLine: line,
      );
    }

    // Parse HTTP response with payment-related API path
    final httpRespMatch = _httpResponseRegex.firstMatch(line);
    if (httpRespMatch != null) {
      final respStr = httpRespMatch.group(1) ?? '';

      final apiPathMatch = RegExp(r'api_path:\s*(/[^,]+)').firstMatch(respStr);
      final apiPath = apiPathMatch?.group(1)?.trim();
      if (apiPath == null) return null;

      final isPaymentRelated = _paymentApiPaths.any((p) => apiPath.contains(p));
      if (!isPaymentRelated) return null;

      final timestamp = _extractTimestamp(line);
      if (timestamp == null) return null;

      final orderIdMatch = RegExp(r'localOrderId:\s*(\S+?)(?:,|\s)').firstMatch(respStr);
      final localOrderId = orderIdMatch?.group(1)?.trim() ?? '';

      String? terminalSn;

      if (apiPath.contains('/payment/terminal/detail')) {
        final snMatch = RegExp(r'"sn"\s*:\s*"([^"]+)"').firstMatch(respStr);
        terminalSn = snMatch?.group(1);
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'terminal_query' : localOrderId,
          timestamp: timestamp,
          eventType: 'Terminal Query',
          apiPath: apiPath,
          terminalSn: terminalSn,
          rawLine: line,
        );
      }

      if (apiPath.contains('/order/payment/charge')) {
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
          timestamp: timestamp,
          eventType: 'Payment Charge',
          apiPath: apiPath,
          rawLine: line,
        );
      }

      if (apiPath.contains('/order/payment/preAuth/callback')) {
        final statusMatch = RegExp(r'"status"\s*:\s*"?(\w+)"?').firstMatch(respStr);
        final txInfoMatch = RegExp(r'transactionInfo.*?acquirerResponseCode=(\w+)').firstMatch(respStr);
        final cardMatch = RegExp(r'cardSummary=(\d+)').firstMatch(respStr);
        final pspMatch = RegExp(r'pspReference=(\S+?)(&|"|$|\s)').firstMatch(respStr);

        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
          timestamp: timestamp,
          eventType: 'PreAuth Callback',
          apiPath: apiPath,
          status: statusMatch?.group(1),
          acquirerResponseCode: txInfoMatch?.group(1),
          cardSummary: cardMatch?.group(1),
          pspReference: pspMatch?.group(1),
          rawLine: line,
        );
      }

      if (apiPath.contains('/order/submit')) {
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
          timestamp: timestamp,
          eventType: 'Order Submit',
          apiPath: apiPath,
          rawLine: line,
        );
      }

      if (apiPath.contains('/shop/payment/list')) {
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'payment_list' : localOrderId,
          timestamp: timestamp,
          eventType: 'Payment Methods',
          apiPath: apiPath,
          rawLine: line,
        );
      }

      if (apiPath.contains('/order/split/get')) {
        final amountMatch = RegExp(r'"amount"\s*:\s*(\d+\.?\d*)').firstMatch(respStr);
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
          timestamp: timestamp,
          eventType: 'Order Split',
          apiPath: apiPath,
          amount: amountMatch != null ? double.tryParse(amountMatch.group(1) ?? '') : null,
          rawLine: line,
        );
      }

      if (apiPath.contains('/order/close')) {
        return PaymentEvent(
          localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
          timestamp: timestamp,
          eventType: 'Order Close',
          apiPath: apiPath,
          rawLine: line,
        );
      }

      return PaymentEvent(
        localOrderId: localOrderId.isEmpty ? 'unknown' : localOrderId,
        timestamp: timestamp,
        eventType: 'Payment API',
        apiPath: apiPath,
        rawLine: line,
      );
    }

    // Parse HTTP request for payment charge
    final httpReqMatch = _httpRequestRegex.firstMatch(line);
    if (httpReqMatch != null) {
      final url = httpReqMatch.group(1)?.trim() ?? '';
      if (url.contains('/order/payment/charge')) {
        final timestamp = _extractTimestamp(line);
        if (timestamp == null) return null;
        return PaymentEvent(
          localOrderId: 'pending',
          timestamp: timestamp,
          eventType: 'Payment Request',
          apiPath: url,
          rawLine: line,
        );
      }
    }

    return null;
  }

  DateTime? _extractTimestamp(String line) {
    final match = RegExp(r'(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2}),(\d+)').firstMatch(line);
    if (match == null) return null;
    try {
      final dateStr = match.group(1)!;
      final timeStr = match.group(2)!;
      final millis = match.group(3)!;
      return DateTime.parse('${dateStr}T$timeStr.${millis.padRight(3, '0')}');
    } catch (_) {
      return null;
    }
  }

  String? _extractOrderIdFromContext(String line) {
    final match = RegExp(r'localOrderId[=:]\s*"?(\d{20,})"?').firstMatch(line);
    return match?.group(1);
  }

  List<OrderTimeline> _buildTimelines(List<PaymentEvent> events) {
    // Filter out events with no meaningful order ID
    final meaningfulEvents = events.where((e) =>
      e.localOrderId != 'unknown' &&
      e.localOrderId != 'terminal_query' &&
      e.localOrderId != 'payment_list' &&
      e.localOrderId != 'pending' &&
      e.localOrderId.length > 10
    ).toList();

    // Group by order ID
    final grouped = <String, List<PaymentEvent>>{};
    for (final event in meaningfulEvents) {
      grouped.putIfAbsent(event.localOrderId, () => []).add(event);
    }

    // Build timelines, sorted by start time descending
    final timelines = grouped.entries.map((entry) {
      final sorted = entry.value..sort((a, b) => a.timestamp.compareTo(b.timestamp));

      String? tableInfo;
      double? amount;
      for (final e in sorted) {
        tableInfo ??= e.tableInfo;
        amount ??= e.amount;
      }

      return OrderTimeline(
        localOrderId: entry.key,
        tableInfo: tableInfo,
        amount: amount,
        events: sorted,
      );
    }).toList();

    timelines.sort((a, b) => b.startTime.compareTo(a.startTime));
    return timelines;
  }
}
