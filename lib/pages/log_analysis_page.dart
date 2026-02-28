import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/payment_event.dart';
import '../services/log_analyzer.dart';

class LogAnalysisPage extends StatefulWidget {
  final String logPath;
  const LogAnalysisPage({super.key, required this.logPath});

  @override
  State<LogAnalysisPage> createState() => _LogAnalysisPageState();
}

class _LogAnalysisPageState extends State<LogAnalysisPage> {
  final _analyzer = LogAnalyzer();
  final _searchController = TextEditingController();
  AnalysisResult? _result;
  List<PaymentFlow>? _filtered;
  bool _isLoading = true;
  String? _error;
  int? _expandedIndex;
  PaymentChannel? _channelFilter;
  PaymentFlowStatus? _statusFilter;

  @override
  void initState() {
    super.initState();
    _analyze();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    setState(() { _isLoading = true; _error = null; });
    try {
      final result = await _analyzer.analyze(widget.logPath);
      setState(() { _result = result; _filtered = result.flows; _isLoading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _isLoading = false; });
    }
  }

  void _applyFilters() {
    if (_result == null) return;
    var list = _result!.flows.toList();
    final query = _searchController.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      list = list.where((f) {
        if (f.localOrderId.toLowerCase().contains(query)) return true;
        if (f.orderNo?.toLowerCase().contains(query) ?? false) return true;
        if (f.tableInfo?.toLowerCase().contains(query) ?? false) return true;
        if (f.cardSummary?.contains(query) ?? false) return true;
        if (f.transactionId?.toLowerCase().contains(query) ?? false) return true;
        if (f.terminalSn?.toLowerCase().contains(query) ?? false) return true;
        return false;
      }).toList();
    }
    if (_channelFilter != null) {
      list = list.where((f) => f.channel == _channelFilter).toList();
    }
    if (_statusFilter != null) {
      list = list.where((f) => f.status == _statusFilter).toList();
    }
    setState(() { _filtered = list; _expandedIndex = null; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment Flow Analysis'), centerTitle: true),
      body: _isLoading ? _buildLoading()
          : _error != null ? _buildError()
          : _buildContent(),
    );
  }

  // ─── Loading / Error ───────────────────────────────────────

  Widget _buildLoading() {
    return const Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('Analyzing payment flows...'),
      ]),
    );
  }

  Widget _buildError() {
    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.error_outline, size: 64, color: Colors.red.shade300),
      const SizedBox(height: 16),
      Text('Analysis failed', style: TextStyle(fontSize: 18, color: Colors.red.shade700)),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 48),
        child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
      ),
      const SizedBox(height: 24),
      OutlinedButton.icon(onPressed: _analyze, icon: const Icon(Icons.refresh), label: const Text('Retry')),
    ]));
  }

  // ─── Main Content ──────────────────────────────────────────

  Widget _buildContent() {
    final r = _result!;
    return Column(children: [
      // 全局摘要
      _buildSummaryBar(r),
      // 全局异常
      if (r.globalAnomalies.isNotEmpty) _buildGlobalAnomalies(r.globalAnomalies),
      // 搜索 + 过滤
      _buildFilterBar(),
      const Divider(height: 1),
      // 流程列表
      Expanded(child: _buildFlowList()),
    ]);
  }

  Widget _buildSummaryBar(AnalysisResult r) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      color: Colors.grey.shade50,
      child: Row(children: [
        _summaryChip('${r.totalOrders}', 'Orders', Colors.blue),
        const SizedBox(width: 12),
        _summaryChip('${r.successOrders}', 'Success', Colors.green),
        const SizedBox(width: 12),
        _summaryChip('${r.failedOrders}', 'Failed', Colors.red),
        const SizedBox(width: 12),
        if (r.incompleteOrders > 0) ...[
          _summaryChip('${r.incompleteOrders}', 'Incomplete', Colors.orange),
          const SizedBox(width: 12),
        ],
        const Spacer(),
        Text('${r.parsedEvents} events from ${r.totalLogLines} lines (${r.parseTime.inMilliseconds}ms)',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
      ]),
    );
  }

  Widget _summaryChip(String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: color)),
      ]),
    );
  }

  Widget _buildGlobalAnomalies(List<Anomaly> anomalies) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: anomalies.map((a) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(_severityIcon(a.severity), size: 16, color: _severityColor(a.severity)),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.red.shade800)),
              Text(a.detail, style: TextStyle(fontSize: 11, color: Colors.red.shade600)),
            ])),
          ]),
        )).toList(),
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(children: [
        Expanded(child: SizedBox(
          height: 40,
          child: TextField(
            controller: _searchController,
            onChanged: (_) => _applyFilters(),
            decoration: InputDecoration(
              hintText: 'Search order ID, table, card, transaction...',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(icon: const Icon(Icons.clear, size: 16),
                      onPressed: () { _searchController.clear(); _applyFilters(); })
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              filled: true, fillColor: Colors.grey.shade50,
              isDense: true,
            ),
          ),
        )),
        const SizedBox(width: 8),
        _filterDropdown<PaymentChannel>(
          value: _channelFilter,
          items: PaymentChannel.values,
          labelFn: _channelLabel,
          hint: 'Channel',
          onChanged: (v) { _channelFilter = v; _applyFilters(); },
        ),
        const SizedBox(width: 8),
        _filterDropdown<PaymentFlowStatus>(
          value: _statusFilter,
          items: PaymentFlowStatus.values,
          labelFn: _statusLabel,
          hint: 'Status',
          onChanged: (v) { _statusFilter = v; _applyFilters(); },
        ),
      ]),
    );
  }

  Widget _filterDropdown<T>({
    required T? value,
    required List<T> items,
    required String Function(T) labelFn,
    required String hint,
    required ValueChanged<T?> onChanged,
  }) {
    return SizedBox(
      height: 40,
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: value,
          hint: Text(hint, style: const TextStyle(fontSize: 12)),
          isDense: true,
          borderRadius: BorderRadius.circular(8),
          items: [
            DropdownMenuItem<T?>(value: null, child: Text('All', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
            ...items.map((t) => DropdownMenuItem<T?>(value: t, child: Text(labelFn(t), style: const TextStyle(fontSize: 12)))),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }

  // ─── Flow List ─────────────────────────────────────────────

  Widget _buildFlowList() {
    final list = _filtered ?? [];
    if (list.isEmpty) {
      return Center(child: Text(
        _result!.flows.isEmpty ? 'No payment flows found in logs' : 'No matching flows',
        style: TextStyle(fontSize: 16, color: Colors.grey.shade500),
      ));
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final flow = list[index];
        final isExpanded = _expandedIndex == index;
        return _buildFlowCard(flow, index, isExpanded);
      },
    );
  }

  Widget _buildFlowCard(PaymentFlow flow, int index, bool isExpanded) {
    final statusColor = _flowStatusColor(flow.status);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: isExpanded ? 2 : 0.5,
      child: Column(children: [
        // 卡片头部
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _expandedIndex = isExpanded ? null : index),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              // 状态条
              Container(
                width: 4, height: 52,
                decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 12),
              // 信息区
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  // 支付渠道标签
                  _channelBadge(flow.channel),
                  const SizedBox(width: 8),
                  if (flow.hasPreAuth)
                    _tag('PreAuth', Colors.indigo),
                  if (flow.hasPreAuth) const SizedBox(width: 8),
                  if (flow.amount != null)
                    Text('\$${flow.amount!.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  // 异常计数
                  if (flow.errorCount > 0) ...[
                    Icon(Icons.error, size: 14, color: Colors.red.shade400),
                    const SizedBox(width: 2),
                    Text('${flow.errorCount}', style: TextStyle(fontSize: 11, color: Colors.red.shade400)),
                    const SizedBox(width: 8),
                  ],
                  if (flow.warningCount > 0) ...[
                    Icon(Icons.warning_amber, size: 14, color: Colors.orange.shade400),
                    const SizedBox(width: 2),
                    Text('${flow.warningCount}', style: TextStyle(fontSize: 11, color: Colors.orange.shade400)),
                    const SizedBox(width: 8),
                  ],
                  // 状态
                  _statusBadge(flow.status),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  if (flow.orderNo != null) ...[
                    Text(flow.orderNo!, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(flow.localOrderId,
                      style: TextStyle(fontSize: 10, color: Colors.grey.shade400, fontFamily: 'monospace'),
                      overflow: TextOverflow.ellipsis),
                  ),
                  if (flow.cardSummary != null) ...[
                    const SizedBox(width: 8),
                    Text('****${flow.cardSummary}', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                  ],
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  Text(_formatTime(flow.startTime), style: TextStyle(fontSize: 10, color: Colors.grey.shade400)),
                  const SizedBox(width: 8),
                  Text('${flow.steps.length} steps · ${_formatDuration(flow.totalDuration)}',
                    style: TextStyle(fontSize: 10, color: Colors.grey.shade400)),
                  if (flow.terminalSn != null) ...[
                    const SizedBox(width: 8),
                    Text('SN: ${flow.terminalSn}', style: TextStyle(fontSize: 10, color: Colors.grey.shade400)),
                  ],
                ]),
              ])),
              const SizedBox(width: 8),
              Icon(isExpanded ? Icons.expand_less : Icons.expand_more, color: Colors.grey.shade400),
            ]),
          ),
        ),
        // 展开内容
        if (isExpanded) _buildFlowDetail(flow),
      ]),
    );
  }

  // ─── Flow Detail ───────────────────────────────────────────

  Widget _buildFlowDetail(PaymentFlow flow) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(12), bottomRight: Radius.circular(12)),
      ),
      child: Column(children: [
        const Divider(height: 1),
        // 异常列表
        if (flow.anomalies.isNotEmpty) _buildAnomalySection(flow.anomalies),
        // 步骤时间线
        _buildStepTimeline(flow),
      ]),
    );
  }

  Widget _buildAnomalySection(List<Anomaly> anomalies) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.bug_report, size: 14, color: Colors.red.shade700),
            const SizedBox(width: 6),
            Text('Anomalies (${anomalies.length})',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.red.shade700)),
          ]),
          const SizedBox(height: 6),
          ...anomalies.map((a) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(_severityIcon(a.severity), size: 14, color: _severityColor(a.severity)),
              const SizedBox(width: 6),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                Text(a.detail, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                if (a.suggestion != null)
                  Text('💡 ${a.suggestion}', style: TextStyle(fontSize: 10, color: Colors.blue.shade600)),
              ])),
            ]),
          )),
        ],
      ),
    );
  }

  Widget _buildStepTimeline(PaymentFlow flow) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('Flow Timeline', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
            const Spacer(),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: flow.localOrderId));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Order ID copied'), duration: Duration(seconds: 1)));
              },
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.copy, size: 12, color: Colors.grey.shade500),
                const SizedBox(width: 4),
                Text('Copy Order ID', style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          ...flow.steps.asMap().entries.map((entry) {
            final i = entry.key;
            final step = entry.value;
            final isLast = i == flow.steps.length - 1;
            return _buildStepRow(step, isLast);
          }),
        ],
      ),
    );
  }

  Widget _buildStepRow(FlowStep step, bool isLast) {
    final color = _stepColor(step);
    final hasError = !step.success;

    return InkWell(
      onTap: step.event != null ? () => _showRawLog(step) : null,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // 时间线竖线 + 圆点
            SizedBox(width: 24, child: Column(children: [
              Container(
                width: hasError ? 12 : 10, height: hasError ? 12 : 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: hasError ? Border.all(color: Colors.red, width: 2) : null,
                ),
              ),
              if (!isLast) Expanded(child: Container(width: 1.5, color: Colors.grey.shade300)),
            ])),
            const SizedBox(width: 8),
            // 步骤内容
            Expanded(child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(step.label,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: color)),
                  if (step.elapsed != null && step.elapsed!.inMilliseconds > 500) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: step.elapsed!.inSeconds > 10
                            ? Colors.orange.shade50
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text('+${_formatDuration(step.elapsed!)}',
                        style: TextStyle(fontSize: 9,
                          color: step.elapsed!.inSeconds > 10 ? Colors.orange.shade700 : Colors.grey.shade500,
                          fontFamily: 'monospace')),
                    ),
                  ],
                  const Spacer(),
                  Text(_formatTimeFull(step.timestamp),
                    style: TextStyle(fontSize: 10, color: Colors.grey.shade400)),
                ]),
                if (step.detail != null)
                  Text(step.detail!, style: TextStyle(fontSize: 10, color: Colors.grey.shade500, fontFamily: 'monospace')),
                // 关键字段标签
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (step.errCode != null)
                    _miniTag('${step.errCode}: ${step.errMessage ?? ""}', Colors.red),
                  if (step.acquirerResponseCode != null)
                    _miniTag('Response: ${step.acquirerResponseCode}',
                      step.acquirerResponseCode == 'APPROVED' ? Colors.green : Colors.red),
                  if (step.transactionId != null)
                    _miniTag('TxID: ${step.transactionId}', Colors.indigo),
                  if (step.cardSummary != null)
                    _miniTag('Card: ****${step.cardSummary}', Colors.blueGrey),
                  if (step.amount != null)
                    _miniTag('Amount: \$${step.amount!.toStringAsFixed(2)}', Colors.teal),
                  if (step.tipAmount != null)
                    _miniTag('Tip: \$${step.tipAmount!.toStringAsFixed(2)}', Colors.purple),
                ]),
              ]),
            )),
            if (step.event != null)
              Icon(Icons.chevron_right, size: 14, color: Colors.grey.shade300),
          ]),
        ),
      ),
    );
  }

  void _showRawLog(FlowStep step) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(children: [
          Expanded(child: Text(step.label, style: const TextStyle(fontSize: 15))),
          IconButton(
            icon: const Icon(Icons.copy, size: 16),
            tooltip: 'Copy raw log',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: step.event!.rawLine));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied'), duration: Duration(seconds: 1)));
            },
          ),
        ]),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _detailRow('Time', _formatTimeFull(step.timestamp)),
              if (step.event?.apiPath != null) _detailRow('API', step.event!.apiPath!),
              if (step.transactionId != null) _detailRow('Transaction ID', step.transactionId!),
              if (step.acquirerResponseCode != null) _detailRow('Response Code', step.acquirerResponseCode!),
              if (step.cardSummary != null) _detailRow('Card', '****${step.cardSummary}'),
              if (step.errCode != null) _detailRow('Error Code', step.errCode!),
              if (step.errMessage != null) _detailRow('Error Message', step.errMessage!),
              if (step.amount != null) _detailRow('Amount', '\$${step.amount!.toStringAsFixed(2)}'),
              if (step.tipAmount != null) _detailRow('Tip', '\$${step.tipAmount!.toStringAsFixed(2)}'),
              const SizedBox(height: 16),
              Text('Raw Log', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                child: SelectableText(step.event!.rawLine, style: const TextStyle(fontSize: 10, fontFamily: 'monospace')),
              ),
            ],
          )),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500))),
        Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 12, fontFamily: 'monospace'))),
      ]),
    );
  }

  // ─── UI Helpers ────────────────────────────────────────────

  Widget _channelBadge(PaymentChannel channel) {
    final (label, color) = switch (channel) {
      PaymentChannel.adyenNfc => ('Tap to Pay', Colors.deepPurple),
      PaymentChannel.adyenTerminal => ('Card Machine', Colors.indigo),
      PaymentChannel.eftPay => ('EftPay', Colors.blue),
      PaymentChannel.cash => ('Cash', Colors.green),
      PaymentChannel.voucher => ('Voucher', Colors.orange),
      PaymentChannel.giftCard => ('Gift Card', Colors.pink),
      PaymentChannel.mixed => ('Mixed', Colors.teal),
      PaymentChannel.unknown => ('Unknown', Colors.grey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _statusBadge(PaymentFlowStatus status) {
    final color = _flowStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
      child: Text(_statusLabel(status),
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(3)),
      child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: color)),
    );
  }

  Widget _miniTag(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(3)),
        child: Text(text, style: TextStyle(fontSize: 9, color: color, fontFamily: 'monospace')),
      ),
    );
  }

  Color _flowStatusColor(PaymentFlowStatus status) => switch (status) {
    PaymentFlowStatus.success => Colors.green,
    PaymentFlowStatus.failed => Colors.red,
    PaymentFlowStatus.incomplete => Colors.orange,
    PaymentFlowStatus.unknown => Colors.grey,
  };

  Color _stepColor(FlowStep step) {
    if (!step.success) return Colors.red;
    return switch (step.type) {
      FlowStepType.sdkResult || FlowStepType.sdkCall => Colors.deepPurple,
      FlowStepType.paymentCharge || FlowStepType.doCharge => Colors.blue,
      FlowStepType.paymentCallback || FlowStepType.prePayInit || FlowStepType.preAuthCalculate => Colors.indigo,
      FlowStepType.tipUpdate || FlowStepType.tipAdd => Colors.purple,
      FlowStepType.orderClose || FlowStepType.orderSubmit => Colors.green,
      FlowStepType.orderDetail => step.success ? Colors.green : Colors.orange,
      FlowStepType.retry => Colors.orange,
      FlowStepType.error => Colors.red,
      FlowStepType.terminalQuery => Colors.cyan,
      _ => Colors.grey,
    };
  }

  Color _severityColor(AnomalySeverity s) => switch (s) {
    AnomalySeverity.info => Colors.blue,
    AnomalySeverity.warning => Colors.orange,
    AnomalySeverity.error => Colors.red,
    AnomalySeverity.critical => Colors.red.shade900,
  };

  IconData _severityIcon(AnomalySeverity s) => switch (s) {
    AnomalySeverity.info => Icons.info_outline,
    AnomalySeverity.warning => Icons.warning_amber,
    AnomalySeverity.error => Icons.error_outline,
    AnomalySeverity.critical => Icons.dangerous,
  };

  String _channelLabel(PaymentChannel c) => switch (c) {
    PaymentChannel.adyenNfc => 'Tap to Pay',
    PaymentChannel.adyenTerminal => 'Card Machine',
    PaymentChannel.eftPay => 'EftPay',
    PaymentChannel.cash => 'Cash',
    PaymentChannel.voucher => 'Voucher',
    PaymentChannel.giftCard => 'Gift Card',
    PaymentChannel.mixed => 'Mixed',
    PaymentChannel.unknown => 'Unknown',
  };

  String _statusLabel(PaymentFlowStatus s) => switch (s) {
    PaymentFlowStatus.success => 'Success',
    PaymentFlowStatus.failed => 'Failed',
    PaymentFlowStatus.incomplete => 'Incomplete',
    PaymentFlowStatus.unknown => 'Unknown',
  };

  String _formatTime(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';

  String _formatTimeFull(DateTime dt) =>
    '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${_formatTime(dt)}.${dt.millisecond.toString().padLeft(3, '0')}';

  String _formatDuration(Duration d) {
    if (d.inMinutes > 0) return '${d.inMinutes}m${d.inSeconds % 60}s';
    if (d.inSeconds > 0) return '${d.inSeconds}.${(d.inMilliseconds % 1000 ~/ 100)}s';
    return '${d.inMilliseconds}ms';
  }
}
