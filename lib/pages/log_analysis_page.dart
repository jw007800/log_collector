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
  List<OrderTimeline>? _timelines;
  List<OrderTimeline>? _filtered;
  bool _isLoading = true;
  String? _error;
  int? _expandedIndex;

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
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final timelines = await _analyzer.analyze(widget.logPath);
      setState(() {
        _timelines = timelines;
        _filtered = timelines;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _onSearch(String query) {
    if (_timelines == null) return;
    setState(() {
      if (query.isEmpty) {
        _filtered = _timelines;
      } else {
        _filtered = _timelines!.where((t) {
          if (t.localOrderId.contains(query)) return true;
          if (t.tableInfo?.contains(query) ?? false) return true;
          if (t.cardInfo?.contains(query) ?? false) return true;
          if (t.transactionId?.contains(query) ?? false) return true;
          return false;
        }).toList();
      }
      _expandedIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Log Analysis'),
        centerTitle: true,
        actions: [
          if (_timelines != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  '${_filtered?.length ?? 0} / ${_timelines!.length} orders',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
              ),
            ),
        ],
      ),
      body: _isLoading
          ? _buildLoading()
          : _error != null
              ? _buildError()
              : _buildContent(),
    );
  }

  Widget _buildLoading() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Analyzing logs...'),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 64, color: Colors.red.shade300),
          const SizedBox(height: 16),
          Text('Analysis failed', style: TextStyle(fontSize: 18, color: Colors.red.shade700)),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _analyze,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_timelines == null || _timelines!.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text('No payment events found', style: TextStyle(fontSize: 18, color: Colors.grey.shade500)),
            const SizedBox(height: 8),
            Text('This log file may not contain payment data',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade400)),
          ],
        ),
      );
    }

    return Column(
      children: [
        _buildSearchBar(),
        const Divider(height: 1),
        Expanded(child: _buildTimelineList()),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: TextField(
        controller: _searchController,
        onChanged: _onSearch,
        decoration: InputDecoration(
          hintText: 'Search by Order ID, Table, Card number, Transaction ID...',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    _onSearch('');
                  },
                )
              : null,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          filled: true,
          fillColor: Colors.grey.shade50,
        ),
      ),
    );
  }

  Widget _buildTimelineList() {
    final list = _filtered ?? [];
    if (list.isEmpty) {
      return Center(
        child: Text('No matching orders', style: TextStyle(color: Colors.grey.shade500)),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final timeline = list[index];
        final isExpanded = _expandedIndex == index;
        return _buildOrderCard(timeline, index, isExpanded);
      },
    );
  }

  Widget _buildOrderCard(OrderTimeline timeline, int index, bool isExpanded) {
    final statusColor = _getStatusColor(timeline.finalStatus);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: isExpanded ? 2 : 0.5,
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expandedIndex = isExpanded ? null : index),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 48,
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (timeline.tableInfo != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  timeline.tableInfo!,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.blue.shade700),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            if (timeline.amount != null)
                              Text(
                                '\$${timeline.amount!.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                timeline.finalStatus ?? 'PENDING',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                timeline.localOrderId,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontFamily: 'monospace'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (timeline.cardInfo != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                '****${timeline.cardInfo}',
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_formatTime(timeline.startTime)} — ${timeline.events.length} events',
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    isExpanded ? Icons.expand_less : Icons.expand_more,
                    color: Colors.grey.shade400,
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded) _buildEventTimeline(timeline),
        ],
      ),
    );
  }

  Widget _buildEventTimeline(OrderTimeline timeline) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(12),
          bottomRight: Radius.circular(12),
        ),
      ),
      child: Column(
        children: [
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Text('Event Timeline', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                const Spacer(),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: timeline.localOrderId));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Order ID copied'), duration: Duration(seconds: 1)),
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy, size: 12, color: Colors.grey.shade500),
                      const SizedBox(width: 4),
                      Text('Copy Order ID', style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...timeline.events.asMap().entries.map((entry) {
            final i = entry.key;
            final event = entry.value;
            final isLast = i == timeline.events.length - 1;
            return _buildEventRow(event, isLast);
          }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildEventRow(PaymentEvent event, bool isLast) {
    final color = _getEventColor(event.eventType);

    return InkWell(
      onTap: () => _showEventDetail(event),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 24,
                child: Column(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(width: 1.5, color: Colors.grey.shade300),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            event.eventType,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: color),
                          ),
                          const Spacer(),
                          Text(
                            _formatTime(event.timestamp),
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                      if (event.apiPath != 'pay_logic' && event.apiPath != 'adyen_sdk')
                        Text(
                          event.apiPath,
                          style: TextStyle(fontSize: 11, color: Colors.grey.shade400, fontFamily: 'monospace'),
                        ),
                      if (event.acquirerResponseCode != null)
                        _buildTag('Response: ${event.acquirerResponseCode}',
                            event.acquirerResponseCode == 'APPROVED' ? Colors.green : Colors.red),
                      if (event.transactionId != null)
                        _buildTag('TxID: ${event.transactionId}', Colors.indigo),
                      if (event.terminalSn != null)
                        _buildTag('Terminal: ${event.terminalSn}', Colors.teal),
                      if (event.cardSummary != null)
                        _buildTag('Card: ****${event.cardSummary}', Colors.blueGrey),
                      if (event.status != null && event.eventType != 'Adyen SDK Response')
                        _buildTag('Status: ${event.status}', Colors.orange),
                    ],
                  ),
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: Colors.grey.shade300),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTag(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: color, fontFamily: 'monospace')),
      ),
    );
  }

  void _showEventDetail(PaymentEvent event) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Text(event.eventType, style: const TextStyle(fontSize: 16)),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.copy, size: 18),
              tooltip: 'Copy raw log',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: event.rawLine));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Raw log copied'), duration: Duration(seconds: 1)),
                );
              },
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailRow('Time', _formatTimeFull(event.timestamp)),
                _detailRow('API', event.apiPath),
                _detailRow('Order ID', event.localOrderId),
                if (event.tableInfo != null) _detailRow('Table', event.tableInfo!),
                if (event.amount != null) _detailRow('Amount', '\$${event.amount!.toStringAsFixed(2)}'),
                if (event.transactionId != null) _detailRow('Transaction ID', event.transactionId!),
                if (event.pspReference != null) _detailRow('PSP Reference', event.pspReference!),
                if (event.acquirerResponseCode != null) _detailRow('Response Code', event.acquirerResponseCode!),
                if (event.cardSummary != null) _detailRow('Card', '****${event.cardSummary}'),
                if (event.terminalSn != null) _detailRow('Terminal SN', event.terminalSn!),
                if (event.paymentMethod != null) _detailRow('Payment Method', event.paymentMethod!),
                if (event.status != null) _detailRow('Status', event.status!),
                const SizedBox(height: 16),
                Text('Raw Log', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    event.rawLine,
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500)),
          ),
          Expanded(
            child: SelectableText(value, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String? status) {
    if (status == null) return Colors.grey;
    switch (status.toUpperCase()) {
      case 'APPROVED':
        return Colors.green;
      case 'DECLINED':
      case 'REFUSED':
      case 'ERROR':
        return Colors.red;
      case '已平账':
        return Colors.green;
      case '未平账':
        return Colors.orange;
      default:
        return Colors.blue;
    }
  }

  Color _getEventColor(String eventType) {
    switch (eventType) {
      case 'Adyen SDK Response':
        return Colors.deepPurple;
      case 'Payment Charge':
      case 'Payment Request':
        return Colors.blue;
      case 'PreAuth Callback':
        return Colors.indigo;
      case 'Order Submit':
        return Colors.green;
      case 'Order Detail':
        return Colors.teal;
      case 'Terminal Query':
        return Colors.cyan;
      case 'Payment Methods':
        return Colors.blueGrey;
      case 'Order Split':
        return Colors.orange;
      case 'Order Close':
        return Colors.brown;
      default:
        return Colors.grey;
    }
  }

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}:'
        '${dt.second.toString().padLeft(2, '0')}';
  }

  String _formatTimeFull(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${_formatTime(dt)}.${dt.millisecond.toString().padLeft(3, '0')}';
  }
}
