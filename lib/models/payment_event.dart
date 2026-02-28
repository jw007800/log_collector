class PaymentEvent {
  final String localOrderId;
  final DateTime timestamp;
  final String eventType;
  final String apiPath;
  final String? tableInfo;
  final double? amount;
  final String? transactionId;
  final String? pspReference;
  final String? acquirerResponseCode;
  final String? cardSummary;
  final String? terminalSn;
  final String? paymentMethod;
  final String? status;
  final String rawLine;
  final Map<String, dynamic>? responseData;

  PaymentEvent({
    required this.localOrderId,
    required this.timestamp,
    required this.eventType,
    required this.apiPath,
    this.tableInfo,
    this.amount,
    this.transactionId,
    this.pspReference,
    this.acquirerResponseCode,
    this.cardSummary,
    this.terminalSn,
    this.paymentMethod,
    this.status,
    required this.rawLine,
    this.responseData,
  });
}

class OrderTimeline {
  final String localOrderId;
  final String? tableInfo;
  final double? amount;
  final List<PaymentEvent> events;

  OrderTimeline({
    required this.localOrderId,
    this.tableInfo,
    this.amount,
    required this.events,
  });

  DateTime get startTime => events.first.timestamp;
  DateTime get endTime => events.last.timestamp;

  String? get finalStatus {
    for (final e in events.reversed) {
      if (e.acquirerResponseCode != null) return e.acquirerResponseCode;
      if (e.status != null) return e.status;
    }
    return null;
  }

  String? get cardInfo {
    for (final e in events.reversed) {
      if (e.cardSummary != null) return e.cardSummary;
    }
    return null;
  }

  String? get transactionId {
    for (final e in events.reversed) {
      if (e.transactionId != null) return e.transactionId;
    }
    return null;
  }
}

class LogEntry {
  final String level;
  final DateTime timestamp;
  final String tag;
  final String message;
  final String rawLine;
  final String? fileName;

  LogEntry({
    required this.level,
    required this.timestamp,
    required this.tag,
    required this.message,
    required this.rawLine,
    this.fileName,
  });
}
