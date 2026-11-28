import 'package:flutter/material.dart';

import '../../core/app_result.dart';
import '../../core/repositories/laboratory_repository.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class EnterResultScreen extends StatefulWidget {
  const EnterResultScreen({
    super.key,
    required this.orderId,
    required this.onFinished,
  });

  final String? orderId;
  final VoidCallback onFinished;

  @override
  State<EnterResultScreen> createState() => _EnterResultScreenState();
}

class _EnterResultScreenState extends State<EnterResultScreen> {
  final _repository = const LaboratoryRepository();
  final Map<String, TextEditingController> _controllers = {};
  final _observations = TextEditingController();
  late Future<AppResult<LabOrder>> _orderFuture;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadOrder();
  }

  @override
  void didUpdateWidget(covariant EnterResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.orderId != oldWidget.orderId) _loadOrder();
  }

  void _loadOrder() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _observations.clear();
    _orderFuture = widget.orderId == null
        ? Future.value(const AppFailure('Choose an order from the queue.'))
        : _repository.loadOrder(widget.orderId!);
    _orderFuture.then((result) {
      if (!mounted) return;
      switch (result) {
        case AppFailure<LabOrder>():
          return;
        case AppSuccess<LabOrder>(:final data):
          for (final parameter in data.params) {
            LabResult? previous;
            for (final row in data.results) {
              if (row.parameterName == parameter.name) {
                previous = row;
                break;
              }
            }
            _controllers[parameter.name] = TextEditingController(
              text: previous?.value ?? '',
            );
          }
          _observations.text = data.observations;
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _observations.dispose();
    super.dispose();
  }

  Flag? _flag(ParamDef parameter) {
    final value = double.tryParse(
      _controllers[parameter.name]?.text.trim() ?? '',
    );
    return value == null ? null : parameter.evaluate(value);
  }

  Future<void> _approve(LabOrder order) async {
    final values = <Map<String, String?>>[];
    final critical = <String>[];
    for (final parameter in order.params) {
      final value = _controllers[parameter.name]?.text.trim() ?? '';
      if (value.isEmpty) {
        _snack('Enter a result for ${parameter.name}.');
        return;
      }
      final flag = double.tryParse(value);
      if (flag != null && parameter.evaluate(flag)?.isCritical == true) {
        critical.add('${parameter.name}: $value ${parameter.unit}'.trim());
      }
      values.add({
        'lab_test_parameter_id': parameter.id,
        'parameter_name': parameter.name,
        'result_value': value,
        'observations': _observations.text.trim(),
      });
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save and complete order?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Results for ${order.testName} will be saved.'),
            if (critical.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Critical results will create an alert:'),
              for (final item in critical) Text(item),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continue editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save results'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    setState(() => _saving = true);
    final result = await _repository.saveResults(
      orderId: order.id,
      results: values,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case AppSuccess<void>():
        _snack('Results saved and order completed.');
        widget.onFinished();
      case AppFailure<void>(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _approve(order),
            ),
          ),
        );
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppResult<LabOrder>>(
    future: _orderFuture,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return _state(
          'Unable to load this lab order.',
          onRetry: () => setState(_loadOrder),
        );
      }
      final result = snapshot.data;
      if (result == null) return _state('No records yet');
      return switch (result) {
        AppFailure<LabOrder>(:final message) => _state(
          message,
          onRetry: () => setState(_loadOrder),
        ),
        AppSuccess<LabOrder>(:final data) => _form(data),
      };
    },
  );

  Widget _state(String message, {VoidCallback? onRetry}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _form(LabOrder order) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _card(
        child: Wrap(
          spacing: 24,
          runSpacing: 12,
          children: [
            _info('Patient', '${order.patientName} · ${order.patientId}'),
            _info('Investigation', order.testName),
            _info('Ordering doctor', order.doctor),
            _info(
              'Priority',
              order.priority == Priority.stat ? 'Stat / Emergency' : 'Routine',
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      for (final parameter in order.params) _parameterCard(parameter),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Laboratory observations',
              style: inter(13.5, w: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _observations,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'Enter observations...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                TextButton(
                  onPressed: widget.onFinished,
                  child: const Text('Cancel'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _saving ? null : () => _approve(order),
                  icon: const Icon(Icons.check),
                  label: Text(_saving ? 'Saving…' : 'Save and complete'),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  Widget _parameterCard(ParamDef parameter) {
    final flag = _flag(parameter);
    final color =
        flag?.isCritical == true || flag == Flag.low || flag == Flag.high
        ? AppColors.red
        : AppColors.text;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    parameter.name,
                    style: inter(13.5, w: FontWeight.w700),
                  ),
                ),
                Text(
                  parameter.hasReferenceRange
                      ? (flag?.label ?? 'Awaiting value')
                      : 'No reference range set',
                  style: inter(
                    11,
                    w: FontWeight.w600,
                    color: parameter.hasReferenceRange
                        ? (flag?.isNormal == true ? AppColors.green : color)
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controllers[parameter.name],
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a result'
                  : null,
              decoration: InputDecoration(
                labelText: 'Result value',
                suffixText: parameter.unit.isEmpty ? null : parameter.unit,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Reference range: ${parameter.range}',
              style: inter(11.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(14),
    decoration: cardDeco(),
    child: child,
  );

  Widget _info(String label, String value) => SizedBox(
    width: 210,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Caption(label),
        const SizedBox(height: 3),
        Text(value, style: inter(12.5, w: FontWeight.w600)),
      ],
    ),
  );
}
