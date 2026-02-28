import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import '../models/payment_event.dart';

class LogAnalyzer {
  // ─── 日志行格式正则 ────────────────────────────────────────
  // 格式: LEVEL - YYYY-MM-DD HH:MM:SS,mmm - EPOCH - [ #0 CLASS.METHOD (...) ] - MESSAGE
  // 或带 ADB 前缀: I/flutter (PID): LEVEL - ...
  static final _logLineRegex = RegExp(
    r'(?:I/flutter\s*\(\d+\):\s*)?'
    r'(INFO|ERROR|DEBUG|WARNING|WARN)\s*-\s*'
    r'(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2}),(\d+)\s*-\s*'
    r'\d+\s*-\s*'
    r'\[\s*#\d+\s+(.*?)\s*\]\s*-\s*'
    r'(.*)',
  );

  // rs-http 请求: rs-http {epoch}: request: url:{path}
  static final _httpRequestRegex = RegExp(
    r'rs-http\s+\d+:\s*request:\s*url:(.+)',
  );

  // rs-http 响应: rs-http {epoch}: response: {key: val, ...}
  static final _httpResponseRegex = RegExp(
    r'rs-http\s+\d+:\s*response:\s*\{(.+)\}$',
  );

  // ─── 支付相关 API 路径 ─────────────────────────────────────
  // 路径按长度倒序排列，确保长路径优先匹配，避免 /charge 误匹配 /charge/callback
  static const _paymentApiPaths = [
    ('/order/payment/charge/callback', FlowStepType.paymentCallback),
    ('/order/payment/preAuth/callback', FlowStepType.paymentCallback),
    ('/order/payment/calculatePreAuth', FlowStepType.preAuthCalculate),
    ('/order/payment/updatePreAuthTip', FlowStepType.tipUpdate),
    ('/order/payment/preAuth/adjust', FlowStepType.preAuthAdjust),
    ('/order/payment/preCharge', FlowStepType.prePayInit),
    ('/order/payment/preAuth', FlowStepType.prePayInit),
    ('/order/payment/charge', FlowStepType.paymentCharge),
    ('/payment/terminal/detail', FlowStepType.terminalQuery),
    ('/shop/payment/list', FlowStepType.paymentMethodQuery),
    ('/order/tip/add', FlowStepType.tipAdd),
    ('/order/submit', FlowStepType.orderSubmit),
    ('/order/close', FlowStepType.orderClose),
    ('/order/split/get', FlowStepType.orderSplit),
  ];

  // ─── 业务日志模式 ─────────────────────────────────────────
  // PayLogic 订单状态
  static final _payLogicOrderRegex = RegExp(
    r'结账页子单\s+单号=(.+?)\s+localOrderId=(\S+)\s+关单=(true|false)\s+平账=(true|false)',
  );

  // Adyen SDK 返回结果
  static final _adyenSdkResultRegex = RegExp(
    r'adyen支付-调用adyen插件返回结果',
  );

  // 预授权 Tap to Pay SDK 返回
  static final _preAuthTapToPayRegex = RegExp(
    r'预授权TapToPay-Adyen SDK返回',
  );

  // EftPay SDK 返回
  static final _eftPaySdkResultRegex = RegExp(
    r'eftPay支付.*调用eftPay插件返回结果',
  );

  // updatePreAuthTip 重试
  static final _tipRetryRegex = RegExp(
    r'updatePreAuthTip\s+第(\d+)次失败',
  );

  // updatePreAuthTip 全部失败
  static final _tipAllFailRegex = RegExp(
    r'updatePreAuthTip\s+(\d+)次均失败',
  );

  // updatePreAuthTip 入口日志
  static final _tipEntryRegex = RegExp(
    r'→\s*走\s*updatePreAuthTip.*preAuthId=(\S+?)(?:,|\s).*amount=(\S+?)(?:,|\s).*tipAmount=(\S+?)(?:,|\s)',
  );

  // 普通小费入口
  static final _normalTipRegex = RegExp(
    r'→\s*走\s*/order/tip/add.*tipAmount=(\S+)',
  );

  // 创建预支付失败
  static final _prePayFailRegex = RegExp(
    r'adyen支付-创建预支付返回结果.*?(result 返回为空|paymentId为空|saleToPOIRequest为空)',
  );

  // EftPay 支付状态
  static final _eftPayStatusRegex = RegExp(
    r'eftPay支付.*?(支付成功|支付失败|创建预支付返回结果)',
  );

  // Bugly 上传的 SDK 异常
  static final _buglyAdyenRegex = RegExp(
    r'Adyen支付异常.*SDK报失败但有transactionID',
  );

  // 预授权流程检查
  static final _preAuthCheckRegex = RegExp(
    r'预授权检查.*isPreAuthMode=(true|false).*hasPreAuth=(true|false)',
  );

  // doCharge 日志
  static final _doChargeRegex = RegExp(
    r'doCharge\s+返回结果.*?(成功|失败)',
  );

  // ─── 公共 API ──────────────────────────────────────────────

  Future<AnalysisResult> analyze(String path) async {
    final sw = Stopwatch()..start();

    final contents = await _readLogContents(path);
    final allEvents = <LogEvent>[];
    int totalLines = 0;

    for (final entry in contents.entries) {
      final lines = entry.value.split('\n');
      totalLines += lines.length;
      for (final line in lines) {
        final event = _parseLine(line, entry.key);
        if (event != null) allEvents.add(event);
      }
    }

    allEvents.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final flows = _buildFlows(allEvents);

    final globalAnomalies = _detectGlobalAnomalies(flows);

    sw.stop();
    return AnalysisResult(
      flows: flows,
      globalAnomalies: globalAnomalies,
      totalLogLines: totalLines,
      parsedEvents: allEvents.length,
      parseTime: sw.elapsed,
    );
  }

  // ─── 日志读取 ──────────────────────────────────────────────

  Future<Map<String, String>> _readLogContents(String path) async {
    final result = <String, String>{};

    if (path.toLowerCase().endsWith('.zip')) {
      final bytes = await File(path).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive) {
        if (!file.isFile || !file.name.endsWith('.log')) continue;
        result[file.name] = utf8.decode(file.content as List<int>, allowMalformed: true);
      }
      return result;
    }

    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.directory) {
      await for (final entity in Directory(path).list(recursive: true)) {
        if (entity is File && entity.path.endsWith('.log')) {
          try {
            result[entity.uri.pathSegments.last] = await entity.readAsString();
          } catch (e) {
            debugPrint('[LogAnalyzer] Failed to read ${entity.path}: $e');
          }
        }
      }
    } else if (type == FileSystemEntityType.file) {
      result[path.split('/').last] = await File(path).readAsString();
    }

    return result;
  }

  // ─── 日志行解析 ─────────────────────────────────────────────

  LogEvent? _parseLine(String line, String fileName) {
    if (line.trim().isEmpty) return null;

    final match = _logLineRegex.firstMatch(line);
    if (match == null) return null;

    final levelStr = match.group(1)!;
    final dateStr = match.group(2)!;
    final timeStr = match.group(3)!;
    final millis = match.group(4)!;
    final source = match.group(5)!;
    final message = match.group(6)!;

    final level = switch (levelStr) {
      'ERROR' => LogLevel.error,
      'WARNING' || 'WARN' => LogLevel.warning,
      'DEBUG' => LogLevel.debug,
      _ => LogLevel.info,
    };

    DateTime timestamp;
    try {
      timestamp = DateTime.parse('${dateStr}T$timeStr.${millis.padRight(3, '0')}');
    } catch (_) {
      return null;
    }

    // 尝试解析 HTTP 日志
    final httpReq = _httpRequestRegex.firstMatch(message);
    if (httpReq != null) {
      return LogEvent(
        timestamp: timestamp,
        level: level,
        source: source,
        message: message,
        rawLine: line,
        fileName: fileName,
        isRequest: true,
        apiPath: httpReq.group(1)?.trim(),
      );
    }

    final httpResp = _httpResponseRegex.firstMatch(message);
    if (httpResp != null) {
      return _parseHttpResponse(httpResp.group(1)!, timestamp, level, source, message, line, fileName);
    }

    // 非 HTTP 日志也返回，用于业务逻辑分析
    return LogEvent(
      timestamp: timestamp,
      level: level,
      source: source,
      message: message,
      rawLine: line,
      fileName: fileName,
    );
  }

  LogEvent _parseHttpResponse(
    String respStr, DateTime timestamp, LogLevel level,
    String source, String message, String rawLine, String fileName,
  ) {
    String? apiPath;
    String? localOrderId;
    String? shopId;
    String? paramStr;
    String? responseStr;
    bool? apiSuccess;
    String? errCode;
    String? errMessage;

    // 手工解析 Dart Map.toString() 格式（非标准 JSON）
    final apiMatch = RegExp(r'api_path:\s*(/[^,}]+)').firstMatch(respStr);
    apiPath = apiMatch?.group(1)?.trim();

    final orderIdMatch = RegExp(r'localOrderId:\s*(\S+?)(?:,|\s|\})').firstMatch(respStr);
    localOrderId = orderIdMatch?.group(1)?.trim();

    final shopIdMatch = RegExp(r'shopId:\s*(\S+?)(?:,|\s|\})').firstMatch(respStr);
    shopId = shopIdMatch?.group(1)?.trim();

    final paramMatch = RegExp(r'param:\s*(\{.+?\})(?:,\s*client_routing|\s*,\s*response)').firstMatch(respStr);
    paramStr = paramMatch?.group(1);

    // 解析 response JSON 部分
    final respJsonMatch = RegExp(r'response:\s*(\{.+\})\s*$').firstMatch(respStr);
    if (respJsonMatch != null) {
      responseStr = respJsonMatch.group(1);
      try {
        final respMap = json.decode(responseStr!);
        if (respMap is Map) {
          apiSuccess = respMap['success'] == true;
          errCode = respMap['errCode']?.toString();
          errMessage = respMap['errMessage']?.toString();

          // 嵌套 data 中的 success
          if (respMap['data'] is Map) {
            final data = respMap['data'] as Map;
            apiSuccess = data['success'] == true;
            errCode ??= data['errCode']?.toString();
            errMessage ??= data['errMessage']?.toString();
          }
        }
      } catch (_) {}
    }

    return LogEvent(
      timestamp: timestamp,
      level: level,
      source: source,
      message: message,
      rawLine: rawLine,
      fileName: fileName,
      apiPath: apiPath,
      localOrderId: localOrderId,
      shopId: shopId,
      paramStr: paramStr,
      responseStr: responseStr,
      apiSuccess: apiSuccess,
      errCode: errCode,
      errMessage: errMessage,
    );
  }

  // ─── 流程构建 ──────────────────────────────────────────────

  List<PaymentFlow> _buildFlows(List<LogEvent> events) {
    final orderEvents = <String, List<LogEvent>>{};
    final orphanEvents = <LogEvent>[];

    for (final event in events) {
      String? orderId = event.localOrderId;

      // 从业务日志中提取 orderId
      if (orderId == null || orderId.isEmpty) {
        final orderMatch = _payLogicOrderRegex.firstMatch(event.message);
        if (orderMatch != null) {
          orderId = orderMatch.group(2);
        }
      }
      if (orderId == null || orderId.isEmpty) {
        orderId = _extractOrderIdFromMessage(event.message);
      }

      if (orderId != null && orderId.isNotEmpty && orderId.length > 10) {
        orderEvents.putIfAbsent(orderId, () => []).add(event);
      } else if (_isPaymentRelated(event)) {
        orphanEvents.add(event);
      }
    }

    // 尝试将孤儿事件归属到最近的订单
    _assignOrphanEvents(orderEvents, orphanEvents);

    final flows = <PaymentFlow>[];
    for (final entry in orderEvents.entries) {
      final flow = _buildSingleFlow(entry.key, entry.value);
      if (flow != null) flows.add(flow);
    }

    flows.sort((a, b) => b.startTime.compareTo(a.startTime));
    return flows;
  }

  PaymentFlow? _buildSingleFlow(String localOrderId, List<LogEvent> events) {
    events.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final steps = <FlowStep>[];
    final anomalies = <Anomaly>[];
    String? tableInfo;
    String? orderNo;
    double? amount;
    String? cardSummary;
    String? transactionId;
    String? terminalSn;
    bool hasPreAuth = false;
    var channel = PaymentChannel.unknown;

    for (final event in events) {
      // ── HTTP 响应事件 ──
      if (event.apiPath != null && !event.isRequest) {
        final stepType = _matchApiPath(event.apiPath!);
        if (stepType != null) {
          final step = _buildHttpStep(stepType, event);
          steps.add(step);

          // 提取关键信息
          if (step.errCode != null) {
            anomalies.add(_buildApiAnomaly(step));
          }
          if (stepType == FlowStepType.prePayInit ||
              stepType == FlowStepType.preAuthCalculate ||
              stepType == FlowStepType.tipUpdate) {
            hasPreAuth = true;
          }
          if (stepType == FlowStepType.paymentCallback) {
            hasPreAuth = true;
            cardSummary ??= _extractField(event.responseStr, r'cardSummary=(\d+)');
            transactionId ??= _extractField(event.responseStr, r'pspReference=(\S+?)(?:&|"|$|\s)');
          }
          if (stepType == FlowStepType.terminalQuery) {
            terminalSn ??= _extractField(event.responseStr, r'"sn"\s*:\s*"([^"]+)"');
            channel = PaymentChannel.adyenTerminal;
          }

          // 从 param 中提取金额
          if (event.paramStr != null) {
            amount ??= _extractDouble(event.paramStr!, r'"amount"\s*:\s*(\d+\.?\d*)');
          }
          continue;
        }
      }

      // ── HTTP 请求事件（仅用于标记，不产生 step）──
      if (event.isRequest) continue;

      // ── 业务日志事件 ──
      final msg = event.message;

      // PayLogic 订单状态
      final orderMatch = _payLogicOrderRegex.firstMatch(msg);
      if (orderMatch != null) {
        orderNo ??= orderMatch.group(1);
        final closed = orderMatch.group(3) == 'true';
        final balanced = orderMatch.group(4) == 'true';
        steps.add(FlowStep(
          type: FlowStepType.orderDetail,
          timestamp: event.timestamp,
          label: balanced && closed ? '订单完结' : '订单状态',
          detail: '关单=$closed 平账=$balanced',
          level: balanced && closed ? LogLevel.info : LogLevel.warning,
          success: balanced && closed,
          event: event,
        ));
        continue;
      }

      // Adyen SDK 返回
      if (_adyenSdkResultRegex.hasMatch(msg)) {
        channel = channel == PaymentChannel.unknown ? PaymentChannel.adyenNfc : channel;
        final step = _buildSdkResultStep(event, 'Adyen');
        steps.add(step);
        transactionId ??= step.transactionId;
        cardSummary ??= step.cardSummary;
        if (!step.success) {
          anomalies.add(_buildSdkAnomaly(step, 'Adyen'));
        }
        continue;
      }

      // 预授权 TapToPay SDK 返回
      if (_preAuthTapToPayRegex.hasMatch(msg)) {
        channel = PaymentChannel.adyenNfc;
        hasPreAuth = true;
        final step = _buildSdkResultStep(event, 'PreAuth TapToPay');
        steps.add(step);
        transactionId ??= step.transactionId;
        cardSummary ??= step.cardSummary;
        if (!step.success) {
          anomalies.add(_buildSdkAnomaly(step, 'PreAuth TapToPay'));
        }
        continue;
      }

      // EftPay SDK 返回
      if (_eftPaySdkResultRegex.hasMatch(msg)) {
        channel = PaymentChannel.eftPay;
        final step = _buildSdkResultStep(event, 'EftPay');
        steps.add(step);
        transactionId ??= step.transactionId;
        continue;
      }

      // Bugly 异常上报（SDK 失败但有 transactionID）
      if (_buglyAdyenRegex.hasMatch(msg)) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.critical,
          title: 'SDK 报失败但存在 transactionID',
          detail: 'Adyen SDK 返回 success=false 但携带了 transactionID，'
              '说明终端可能已扣款。需要在 Adyen 后台核实交易状态。',
          suggestion: '检查 Adyen Customer Area 中该 transactionID 对应的交易是否成功扣款',
        ));
        continue;
      }

      // updatePreAuthTip 重试
      final retryMatch = _tipRetryRegex.firstMatch(msg);
      if (retryMatch != null) {
        final attempt = retryMatch.group(1);
        steps.add(FlowStep(
          type: FlowStepType.retry,
          timestamp: event.timestamp,
          label: 'updatePreAuthTip 第$attempt次重试',
          level: LogLevel.warning,
          success: false,
          event: event,
        ));
        continue;
      }

      // updatePreAuthTip 全部失败
      if (_tipAllFailRegex.hasMatch(msg)) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.error,
          title: '预授权小费更新全部失败',
          detail: 'updatePreAuthTip 重试全部耗尽。可能原因：Adyen 异步落库延迟导致服务端查不到支付记录。',
          suggestion: '检查 Adyen 终端是否实际完成了预授权，并确认服务端回调是否正常接收',
        ));
        continue;
      }

      // 创建预支付失败
      final prePayFail = _prePayFailRegex.firstMatch(msg);
      if (prePayFail != null) {
        final reason = prePayFail.group(1);
        anomalies.add(Anomaly(
          severity: AnomalySeverity.error,
          title: '创建预支付失败',
          detail: reason ?? '未知原因',
          suggestion: '检查服务端 /order/payment/preAuth 接口是否正常',
        ));
        continue;
      }

      // 普通小费
      if (_normalTipRegex.hasMatch(msg)) {
        final tipMatch = _normalTipRegex.firstMatch(msg);
        steps.add(FlowStep(
          type: FlowStepType.tipAdd,
          timestamp: event.timestamp,
          label: '添加小费 (普通)',
          detail: 'tipAmount=${tipMatch?.group(1)}',
          event: event,
        ));
        continue;
      }

      // updatePreAuthTip 入口
      if (_tipEntryRegex.hasMatch(msg)) {
        hasPreAuth = true;
        continue;
      }

      // doCharge 结果
      final doChargeMatch = _doChargeRegex.firstMatch(msg);
      if (doChargeMatch != null) {
        final ok = doChargeMatch.group(1) == '成功';
        steps.add(FlowStep(
          type: FlowStepType.doCharge,
          timestamp: event.timestamp,
          label: 'doCharge ${ok ? "成功" : "失败"}',
          success: ok,
          level: ok ? LogLevel.info : LogLevel.error,
          event: event,
        ));
        if (!ok) {
          anomalies.add(Anomaly(
            severity: AnomalySeverity.error,
            title: 'doCharge 扣款失败',
            detail: '服务端 doCharge 返回失败',
            suggestion: '检查卡机/localServer 连接和服务端日志',
          ));
        }
        continue;
      }

      // EftPay 状态日志
      if (_eftPayStatusRegex.hasMatch(msg)) {
        channel = PaymentChannel.eftPay;
        continue;
      }

      // 预授权流程检查
      final preAuthCheck = _preAuthCheckRegex.firstMatch(msg);
      if (preAuthCheck != null) {
        final isPreAuthMode = preAuthCheck.group(1) == 'true';
        final hasPreAuthRecord = preAuthCheck.group(2) == 'true';
        if (isPreAuthMode && hasPreAuthRecord) hasPreAuth = true;
        steps.add(FlowStep(
          type: FlowStepType.businessLog,
          timestamp: event.timestamp,
          label: '预授权检查',
          detail: 'mode=$isPreAuthMode, hasRecord=$hasPreAuthRecord',
          event: event,
        ));
        continue;
      }
    }

    if (steps.isEmpty) return null;

    // 推断支付渠道
    if (channel == PaymentChannel.unknown) {
      channel = _inferChannel(steps);
    }

    // 计算步骤间耗时
    _calculateElapsed(steps);

    // 检测流程级异常
    _detectFlowAnomalies(steps, anomalies, channel, hasPreAuth);

    // 判定最终状态
    final status = _determineStatus(steps, anomalies);

    return PaymentFlow(
      localOrderId: localOrderId,
      channel: channel,
      steps: steps,
      anomalies: anomalies,
      status: status,
      tableInfo: tableInfo,
      orderNo: orderNo,
      amount: amount,
      cardSummary: cardSummary,
      transactionId: transactionId,
      terminalSn: terminalSn,
      hasPreAuth: hasPreAuth,
    );
  }

  // ─── 辅助方法 ──────────────────────────────────────────────

  FlowStepType? _matchApiPath(String apiPath) {
    for (final (path, type) in _paymentApiPaths) {
      if (apiPath.contains(path)) return type;
    }
    return null;
  }

  FlowStep _buildHttpStep(FlowStepType type, LogEvent event) {
    final isChargeCallback = event.apiPath?.contains('/charge/callback') ?? false;
    final isPreAuthCallback = event.apiPath?.contains('/preAuth/callback') ?? false;
    final label = switch (type) {
      FlowStepType.paymentMethodQuery => '查询支付方式',
      FlowStepType.terminalQuery => '查询终端信息',
      FlowStepType.paymentCharge => '支付扣款',
      FlowStepType.paymentCallback => isChargeCallback ? '支付结果回调' : '预授权回调',
      FlowStepType.preAuthCalculate => '计算预授权金额',
      FlowStepType.tipUpdate => '更新预授权小费',
      FlowStepType.tipAdd => '添加小费',
      FlowStepType.prePayInit => isPreAuthCallback ? '创建预授权' : '预支付请求',
      FlowStepType.preAuthAdjust => '调整预授权',
      FlowStepType.orderSubmit => '提交订单',
      FlowStepType.orderClose => '关闭订单',
      FlowStepType.orderSplit => '分单查询',
      _ => event.apiPath ?? '未知接口',
    };

    // 对 callback 类型，需要从 param 中提取客户端上报的 success 值
    String? callbackDetail;
    if (type == FlowStepType.paymentCallback && event.paramStr != null) {
      final clientSuccess = _extractField(event.paramStr, r'"success"\s*:\s*(true|false)');
      final txInfo = _extractField(event.paramStr, r'"transactionInfo"\s*:\s*"([^"]*)"');
      final txId = _extractField(event.paramStr, r'"transactionId"\s*:\s*"([^"]*)"');
      final parts = <String>[];
      if (clientSuccess != null) parts.add('clientReported=$clientSuccess');
      if (txId != null) parts.add('txId=$txId');
      if (txInfo != null && txInfo.length < 100) parts.add('txInfo=$txInfo');
      if (parts.isNotEmpty) callbackDetail = parts.join(', ');
    }

    return FlowStep(
      type: type,
      timestamp: event.timestamp,
      label: label,
      detail: callbackDetail ?? event.apiPath,
      level: event.apiSuccess == false ? LogLevel.error : LogLevel.info,
      success: event.apiSuccess != false,
      event: event,
      errCode: event.errCode,
      errMessage: event.errMessage,
      transactionId: event.paramStr != null ? _extractField(event.paramStr, r'"transactionId"\s*:\s*"([^"]*)"') : null,
      amount: event.paramStr != null ? _extractDouble(event.paramStr!, r'"amount"\s*:\s*(\d+\.?\d*)') : null,
      tipAmount: event.paramStr != null ? _extractDouble(event.paramStr!, r'"tipAmount"\s*:\s*(\d+\.?\d*)') : null,
    );
  }

  FlowStep _buildSdkResultStep(LogEvent event, String sdkName) {
    final msg = event.message;
    final successMatch = RegExp(r'success:\s*(true|false)').firstMatch(msg);
    final txIdMatch = RegExp(r'transactionID:\s*(\S+?)(?:,|\s|\})').firstMatch(msg);
    final cardMatch = RegExp(r'cardSummary=(\d+)').firstMatch(msg);
    final respCodeMatch = RegExp(r'acquirerResponseCode=(\w+)').firstMatch(msg);
    final msgMatch = RegExp(r'message:\s*(.+?)(?:,\s*\w+:|$|\})').firstMatch(msg);

    final success = successMatch?.group(1) == 'true';
    final txId = txIdMatch?.group(1);
    final card = cardMatch?.group(1);
    final respCode = respCodeMatch?.group(1);

    return FlowStep(
      type: FlowStepType.sdkResult,
      timestamp: event.timestamp,
      label: '$sdkName SDK ${success ? "成功" : "失败"}',
      detail: respCode != null ? 'responseCode=$respCode' : msgMatch?.group(1),
      level: success ? LogLevel.info : LogLevel.error,
      success: success,
      event: event,
      transactionId: txId,
      cardSummary: card,
      acquirerResponseCode: respCode,
    );
  }

  Anomaly _buildApiAnomaly(FlowStep step) {
    final severity = switch (step.errCode) {
      'POS-001-01001' => AnomalySeverity.error,
      'POS-001-01053' => AnomalySeverity.warning,
      _ => AnomalySeverity.warning,
    };

    final suggestion = switch (step.errCode) {
      'POS-001-01001' => '服务端尚未收到 Adyen 回调。等待几秒后重试，或检查 Adyen webhook 配置',
      'POS-001-01053' => '账单未平账，说明还有未完成的支付。检查是否存在部分支付或未关单',
      _ => '检查服务端日志获取详细错误信息',
    };

    return Anomaly(
      severity: severity,
      title: '${step.label}失败: ${step.errMessage ?? step.errCode}',
      detail: 'errCode=${step.errCode}, errMessage=${step.errMessage}',
      suggestion: suggestion,
      relatedStep: step,
    );
  }

  Anomaly _buildSdkAnomaly(FlowStep step, String sdkName) {
    if (step.transactionId != null && step.transactionId!.isNotEmpty) {
      return Anomaly(
        severity: AnomalySeverity.critical,
        title: '$sdkName SDK 失败但有交易ID',
        detail: 'SDK 报 success=false，但返回了 transactionID=${step.transactionId}。'
            '终端可能已完成扣款！',
        suggestion: '立即检查 Adyen/EftPay 后台该交易 ID 的实际状态',
        relatedStep: step,
      );
    }
    return Anomaly(
      severity: AnomalySeverity.error,
      title: '$sdkName SDK 支付失败',
      detail: step.detail ?? '未知原因',
      suggestion: '检查设备 NFC 功能、网络连接、Adyen 账户状态',
      relatedStep: step,
    );
  }

  PaymentChannel _inferChannel(List<FlowStep> steps) {
    for (final s in steps) {
      if (s.type == FlowStepType.terminalQuery) return PaymentChannel.adyenTerminal;
    }
    for (final s in steps) {
      if (s.type == FlowStepType.sdkResult) {
        if (s.label.contains('EftPay')) return PaymentChannel.eftPay;
        return PaymentChannel.adyenNfc;
      }
    }
    final hasCharge = steps.any((s) => s.type == FlowStepType.paymentCharge);
    final hasPreAuth = steps.any((s) =>
        s.type == FlowStepType.prePayInit ||
        s.type == FlowStepType.tipUpdate ||
        s.type == FlowStepType.paymentCallback);
    if (hasPreAuth) return PaymentChannel.adyenTerminal;
    if (hasCharge) return PaymentChannel.cash;
    return PaymentChannel.unknown;
  }

  void _calculateElapsed(List<FlowStep> steps) {
    for (var i = 1; i < steps.length; i++) {
      final elapsed = steps[i].timestamp.difference(steps[i - 1].timestamp);
      steps[i] = FlowStep(
        type: steps[i].type,
        timestamp: steps[i].timestamp,
        label: steps[i].label,
        detail: steps[i].detail,
        level: steps[i].level,
        success: steps[i].success,
        elapsed: elapsed,
        event: steps[i].event,
        transactionId: steps[i].transactionId,
        errCode: steps[i].errCode,
        errMessage: steps[i].errMessage,
        acquirerResponseCode: steps[i].acquirerResponseCode,
        cardSummary: steps[i].cardSummary,
        amount: steps[i].amount,
        tipAmount: steps[i].tipAmount,
      );
    }
  }

  void _detectFlowAnomalies(List<FlowStep> steps, List<Anomaly> anomalies,
      PaymentChannel channel, bool hasPreAuth) {
    // 检测步骤间超长延迟 (>30s)
    for (final step in steps) {
      if (step.elapsed != null && step.elapsed!.inSeconds > 30) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.warning,
          title: '步骤间延迟过长: ${step.elapsed!.inSeconds}s',
          detail: '在 "${step.label}" 之前等待了 ${step.elapsed!.inSeconds} 秒',
          suggestion: '检查是否有网络延迟、用户操作等待、或异步处理阻塞',
          relatedStep: step,
        ));
      }
    }

    // 检测 SDK 失败但 callback 仍在调用的场景
    final sdkFailedSteps = steps.where((s) => s.type == FlowStepType.sdkResult && !s.success).toList();
    final callbackSteps = steps.where((s) => s.type == FlowStepType.paymentCallback).toList();
    if (sdkFailedSteps.isNotEmpty && callbackSteps.isNotEmpty) {
      for (final sdkStep in sdkFailedSteps) {
        if (sdkStep.transactionId != null && sdkStep.transactionId!.isNotEmpty) {
          final hasFailCallback = callbackSteps.any((c) => !c.success);
          if (hasFailCallback) {
            anomalies.add(Anomaly(
              severity: AnomalySeverity.critical,
              title: 'SDK 失败但终端可能已扣款，且 callback 报告失败',
              detail: 'SDK 返回 success=false 但有 transactionID=${sdkStep.transactionId}，'
                  '同时 charge/callback 也报告了失败状态。\n'
                  '这意味着客户可能已被扣款，但系统不知道支付成功了。',
              suggestion: '1. 在 Adyen 后台查询该 transactionID 的实际扣款状态\n'
                  '2. 如已扣款，需手动更新订单状态\n'
                  '3. 考虑增加服务端主动查询 Adyen 交易状态的兜底逻辑',
              relatedStep: sdkStep,
            ));
          }
        }
      }
    }

    // 检测预授权流程完整性
    if (hasPreAuth) {
      final hasCallback = steps.any((s) => s.type == FlowStepType.paymentCallback);
      final hasTipUpdate = steps.any((s) => s.type == FlowStepType.tipUpdate);
      final hasClose = steps.any((s) => s.type == FlowStepType.orderClose || s.type == FlowStepType.orderSubmit);

      if (!hasCallback && channel != PaymentChannel.adyenNfc) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.warning,
          title: '预授权回调缺失',
          detail: '检测到预授权流程但未找到 preAuth/callback 记录',
          suggestion: '检查终端与服务端的通信是否正常',
        ));
      }
      if (!hasTipUpdate && !steps.any((s) => s.type == FlowStepType.tipAdd)) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.info,
          title: '未找到小费更新记录',
          detail: '预授权流程中未检测到 updatePreAuthTip 或 tip/add',
        ));
      }
      if (!hasClose) {
        anomalies.add(Anomaly(
          severity: AnomalySeverity.warning,
          title: '订单未关单',
          detail: '预授权流程中未检测到 order/close 或 order/submit',
          suggestion: '检查订单是否仍处于打开状态',
        ));
      }
    }
  }

  PaymentFlowStatus _determineStatus(List<FlowStep> steps, List<Anomaly> anomalies) {
    final hasCritical = anomalies.any((a) => a.severity == AnomalySeverity.critical);
    if (hasCritical) return PaymentFlowStatus.failed;

    final hasOrderComplete = steps.any((s) =>
        s.type == FlowStepType.orderDetail && s.success);
    final hasClose = steps.any((s) =>
        (s.type == FlowStepType.orderClose || s.type == FlowStepType.orderSubmit) && s.success);
    if (hasOrderComplete || hasClose) return PaymentFlowStatus.success;

    final hasSdkSuccess = steps.any((s) => s.type == FlowStepType.sdkResult && s.success);
    final hasChargeSuccess = steps.any((s) => s.type == FlowStepType.paymentCharge && s.success);
    if (hasSdkSuccess || hasChargeSuccess) {
      final hasError = anomalies.any((a) => a.severity == AnomalySeverity.error);
      return hasError ? PaymentFlowStatus.incomplete : PaymentFlowStatus.success;
    }

    final hasSdkFail = steps.any((s) => s.type == FlowStepType.sdkResult && !s.success);
    if (hasSdkFail) return PaymentFlowStatus.failed;

    return PaymentFlowStatus.unknown;
  }

  List<Anomaly> _detectGlobalAnomalies(List<PaymentFlow> flows) {
    final anomalies = <Anomaly>[];

    final sdkMismatchCount = flows.where((f) =>
        f.anomalies.any((a) => a.title.contains('SDK 失败但有交易ID') || a.title.contains('SDK报失败但有transactionID'))).length;
    if (sdkMismatchCount > 0) {
      anomalies.add(Anomaly(
        severity: AnomalySeverity.critical,
        title: '发现 $sdkMismatchCount 笔 SDK 状态不一致交易',
        detail: 'SDK 报告失败但存在交易ID，需要逐笔核实 Adyen 后台是否实际扣款',
        suggestion: '优先排查这些订单，避免客户被多扣或少扣',
      ));
    }

    final tipFailCount = flows.where((f) =>
        f.anomalies.any((a) => a.title.contains('预授权小费更新全部失败'))).length;
    if (tipFailCount > 0) {
      anomalies.add(Anomaly(
        severity: AnomalySeverity.error,
        title: '$tipFailCount 笔订单小费更新失败',
        detail: 'updatePreAuthTip 重试全部耗尽，可能是 Adyen 异步落库延迟',
        suggestion: '考虑增加重试间隔或在服务端优化回调处理速度',
      ));
    }

    return anomalies;
  }

  // ─── 工具函数 ──────────────────────────────────────────────

  String? _extractOrderIdFromMessage(String msg) {
    final match = RegExp(r'localOrderId[=:]\s*"?(\d{20,})"?').firstMatch(msg);
    return match?.group(1);
  }

  bool _isPaymentRelated(LogEvent event) {
    if (event.apiPath != null && _matchApiPath(event.apiPath!) != null) return true;
    final msg = event.message;
    return _adyenSdkResultRegex.hasMatch(msg) ||
        _preAuthTapToPayRegex.hasMatch(msg) ||
        _eftPaySdkResultRegex.hasMatch(msg) ||
        _tipRetryRegex.hasMatch(msg) ||
        _payLogicOrderRegex.hasMatch(msg) ||
        _buglyAdyenRegex.hasMatch(msg);
  }

  void _assignOrphanEvents(Map<String, List<LogEvent>> orderEvents, List<LogEvent> orphans) {
    if (orderEvents.isEmpty || orphans.isEmpty) return;
    final orderedKeys = orderEvents.keys.toList();

    for (final orphan in orphans) {
      String? bestOrder;
      Duration? bestDiff;
      for (final key in orderedKeys) {
        final events = orderEvents[key]!;
        for (final e in events) {
          final diff = orphan.timestamp.difference(e.timestamp).abs();
          if (diff.inSeconds < 30 && (bestDiff == null || diff < bestDiff)) {
            bestDiff = diff;
            bestOrder = key;
          }
        }
      }
      if (bestOrder != null) {
        orderEvents[bestOrder]!.add(orphan);
      }
    }
  }

  String? _extractField(String? str, String pattern) {
    if (str == null) return null;
    return RegExp(pattern).firstMatch(str)?.group(1);
  }

  double? _extractDouble(String str, String pattern) {
    final match = RegExp(pattern).firstMatch(str);
    if (match == null) return null;
    return double.tryParse(match.group(1) ?? '');
  }
}
