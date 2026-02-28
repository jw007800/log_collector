class LogFileInfo {
  final String remotePath;
  final String fileName;
  final DateTime? modifiedDate;

  LogFileInfo({
    required this.remotePath,
    required this.fileName,
    this.modifiedDate,
  });

  @override
  String toString() => 'LogFileInfo($fileName, date=$modifiedDate)';
}
