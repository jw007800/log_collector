enum DeviceStatus {
  disconnected,
  unauthorized,
  connected,
}

class DeviceInfo {
  final String id;
  final String? model;
  final String? product;
  final DeviceStatus status;

  DeviceInfo({
    required this.id,
    this.model,
    this.product,
    required this.status,
  });

  String get displayName => model ?? product ?? id;

  @override
  String toString() => 'DeviceInfo(id: $id, model: $model, status: $status)';
}
