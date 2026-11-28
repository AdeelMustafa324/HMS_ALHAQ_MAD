import 'package:flutter/material.dart';

import '../../core/repositories/laboratory_repository.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'report_screen.dart';

class TestQueueScreen extends StatefulWidget {
  const TestQueueScreen({super.key, required this.onEnterResult});

  final void Function(String orderId) onEnterResult;

  @override
  State<TestQueueScreen> createState() => _TestQueueScreenState();
}

class _TestQueueScreenState extends State<TestQueueScreen> {
  final _repository = const LaboratoryRepository();
  final _search = TextEditingController();
  late Stream<List<LabOrder>> _queue;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _queue = _repository.watchQueue();
  }

  void _retryQueue() {
    setState(() => _queue = _repository.watchQueue());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<LabOrder>>(
        stream: _queue,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _messageCard(
              'Unable to load the laboratory queue.',
              onRetry: _retryQueue,
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final orders = (snapshot.data ?? const <LabOrder>[])
              .where(_matches)
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                decoration: cardDeco(),
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _search,
                  onChanged: (value) => setState(() => _query = value.trim()),
                  style: inter(13),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Filter by patient, ID, test or doctor...',
                    hintStyle: inter(12.5, color: AppColors.muted),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 18,
                      color: AppColors.muted,
                    ),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                    filled: true,
                    fillColor: AppColors.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (orders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No records yet',
                      style: inter(13, color: AppColors.muted),
                    ),
                  ),
                ),
              for (final order in orders)
                _OrderCard(
                  order: order,
                  onEnter: () => widget.onEnterResult(order.id),
                  onPdf: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReportPreviewScreen(order: order),
                    ),
                  ),
                ),
            ],
          );
        },
      );

  bool _matches(LabOrder order) {
    if (_query.isEmpty) return true;
    final query = _query.toLowerCase();
    return order.patientName.toLowerCase().contains(query) ||
        order.patientId.toLowerCase().contains(query) ||
        order.testName.toLowerCase().contains(query) ||
        order.doctor.toLowerCase().contains(query);
  }

  Widget _messageCard(String message, {required VoidCallback onRetry}) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onEnter,
    required this.onPdf,
  });

  final LabOrder order;
  final VoidCallback onEnter;
  final VoidCallback onPdf;

  @override
  Widget build(BuildContext context) {
    final done = order.status == OrderStatus.completed;
    final stat = order.priority == Priority.stat;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: cardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  order.patientName,
                  style: inter(14, w: FontWeight.w700),
                ),
              ),
              Pill(
                text: order.status.name,
                bg: done ? AppColors.greenSoft : AppColors.amberSoft,
                fg: done ? AppColors.green : AppColors.amber,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'MR: ${order.patientId}',
            style: inter(11, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          Text(
            order.testName,
            style: inter(13, w: FontWeight.w600, color: AppColors.primary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 10,
            children: [
              _info(
                'Priority',
                stat ? 'Stat / Emergency' : 'Routine',
                color: stat ? AppColors.red : AppColors.text,
              ),
              _info('Ordered by', order.doctor),
              _info('Ordered time', fmtDateTime(order.orderedAt)),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: done
                ? OutlinedButton.icon(
                    onPressed: onPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                    label: const Text('View Report'),
                  )
                : ElevatedButton(
                    onPressed: onEnter,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Enter Results'),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _info(String label, String value, {Color color = AppColors.text}) =>
      SizedBox(
        width: 180,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Caption(label),
            const SizedBox(height: 3),
            Text(value, style: inter(12, color: color)),
          ],
        ),
      );
}
