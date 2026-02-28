/// 日志级别
enum LogLevel { debug, info, warning, error }

/// 支付方式
enum PaymentChannel {
  adyenNfc,       // Adyen Tap to Pay
  adyenTerminal,  // Adyen 卡机
  eftPay,         // EftPay
  cash,           // 现金
  voucher,        // 代金券
  giftCard,       // 礼品卡
  mixed,          // 混合支付
  unknown,
}

/// 流程步骤类型
enum FlowStepType {
  paymentMethodQuery,    // /shop/payment/list
  terminalQuery,         // /payment/terminal/detail
  prePayInit,            // /order/payment/preAuth 或 payByAdyenNfc（SDK预支付）
  sdkCall,               // 调用 SDK（Adyen/EftPay）
  sdkResult,             // SDK 返回结果
  paymentCallback,       // /order/payment/preAuth/callback 或 payByAdyenNfcResult
  paymentCharge,         // /order/payment/charge（直接扣款）
  doCharge,              // doCharge（卡机/localServer）
  preAuthCalculate,      // /order/payment/calculatePreAuth
  tipUpdate,             // /order/payment/updatePreAuthTip
  tipAdd,                // /order/tip/add
  signatureUpload,       // 签名上传（合并在 updatePreAuthTip 中）
  preAuthAdjust,         // /order/payment/preAuth/adjust
  preAuthDelete,         // 预授权删除
  orderSplit,            // /order/split/get
  orderSubmit,           // /order/submit
  orderClose,            // /order/close
  orderDetail,           // PayLogic 订单状态日志
  retry,                 // 重试记录
  error,                 // 错误
  businessLog,           // 业务逻辑日志
}

/// 异常严重级别
enum AnomalySeverity { info, warning, error, critical }

/// 支付流程完成状态
enum PaymentFlowStatus {
  success,     // 完成且成功
  failed,      // 明确失败
  incomplete,  // 流程未完成
  unknown,
}

// ─── 核心数据结构 ───────────────────────────────────────────

/// 一条解析后的日志事件
class LogEvent {
  final DateTime timestamp;
  final LogLevel level;
  final String source;      // 来源 class.method
  final String message;
  final String rawLine;
  final String? fileName;

  // HTTP 相关（仅 rs-http 日志有值）
  final bool isRequest;
  final String? apiPath;
  final String? localOrderId;
  final String? shopId;
  final String? paramStr;
  final String? responseStr;
  final bool? apiSuccess;
  final String? errCode;
  final String? errMessage;

  // SDK 相关
  final String? transactionId;
  final String? transactionInfo;
  final String? acquirerResponseCode;
  final String? cardSummary;
  final String? pspReference;

  LogEvent({
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
    required this.rawLine,
    this.fileName,
    this.isRequest = false,
    this.apiPath,
    this.localOrderId,
    this.shopId,
    this.paramStr,
    this.responseStr,
    this.apiSuccess,
    this.errCode,
    this.errMessage,
    this.transactionId,
    this.transactionInfo,
    this.acquirerResponseCode,
    this.cardSummary,
    this.pspReference,
  });
}

/// 支付流程中的一个步骤
class FlowStep {
  final FlowStepType type;
  final DateTime timestamp;
  final String label;       // 人可读的描述
  final String? detail;     // 详细信息
  final LogLevel level;
  final bool success;
  final Duration? elapsed;  // 距上一步的耗时
  final LogEvent? event;    // 原始日志事件

  // 解析出的关键字段
  final String? transactionId;
  final String? errCode;
  final String? errMessage;
  final String? acquirerResponseCode;
  final String? cardSummary;
  final double? amount;
  final double? tipAmount;

  FlowStep({
    required this.type,
    required this.timestamp,
    required this.label,
    this.detail,
    this.level = LogLevel.info,
    this.success = true,
    this.elapsed,
    this.event,
    this.transactionId,
    this.errCode,
    this.errMessage,
    this.acquirerResponseCode,
    this.cardSummary,
    this.amount,
    this.tipAmount,
  });
}

/// 检测到的异常
class Anomaly {
  final AnomalySeverity severity;
  final String title;
  final String detail;
  final String? suggestion;
  final FlowStep? relatedStep;

  Anomaly({
    required this.severity,
    required this.title,
    required this.detail,
    this.suggestion,
    this.relatedStep,
  });
}

/// 一个订单的完整支付流程
class PaymentFlow {
  final String localOrderId;
  final PaymentChannel channel;
  final List<FlowStep> steps;
  final List<Anomaly> anomalies;
  final PaymentFlowStatus status;

  // 从步骤中提取的摘要信息
  final String? tableInfo;
  final String? orderNo;
  final double? amount;
  final String? cardSummary;
  final String? transactionId;
  final String? terminalSn;
  final bool hasPreAuth;

  PaymentFlow({
    required this.localOrderId,
    required this.channel,
    required this.steps,
    required this.anomalies,
    required this.status,
    this.tableInfo,
    this.orderNo,
    this.amount,
    this.cardSummary,
    this.transactionId,
    this.terminalSn,
    this.hasPreAuth = false,
  });

  DateTime get startTime => steps.first.timestamp;
  DateTime get endTime => steps.last.timestamp;
  Duration get totalDuration => endTime.difference(startTime);

  int get errorCount => anomalies.where((a) =>
      a.severity == AnomalySeverity.error || a.severity == AnomalySeverity.critical).length;
  int get warningCount => anomalies.where((a) => a.severity == AnomalySeverity.warning).length;

  bool get hasErrors => errorCount > 0;
  bool get hasCritical => anomalies.any((a) => a.severity == AnomalySeverity.critical);
}

/// 分析结果汇总
class AnalysisResult {
  final List<PaymentFlow> flows;
  final List<Anomaly> globalAnomalies;
  final int totalLogLines;
  final int parsedEvents;
  final Duration parseTime;

  AnalysisResult({
    required this.flows,
    required this.globalAnomalies,
    required this.totalLogLines,
    required this.parsedEvents,
    required this.parseTime,
  });

  int get totalOrders => flows.length;
  int get successOrders => flows.where((f) => f.status == PaymentFlowStatus.success).length;
  int get failedOrders => flows.where((f) => f.status == PaymentFlowStatus.failed).length;
  int get incompleteOrders => flows.where((f) => f.status == PaymentFlowStatus.incomplete).length;
  int get ordersWithErrors => flows.where((f) => f.hasErrors).length;

  Map<PaymentChannel, int> get channelDistribution {
    final map = <PaymentChannel, int>{};
    for (final f in flows) {
      map[f.channel] = (map[f.channel] ?? 0) + 1;
    }
    return map;
  }
}
