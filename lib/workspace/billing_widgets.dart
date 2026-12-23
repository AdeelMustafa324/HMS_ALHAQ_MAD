import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/schema_repository.dart';
import 'care_widgets.dart';

class BillingSummary extends StatelessWidget {
  const BillingSummary(
    this.command,
    this.record, {
    super.key,
    this.kind,
    this.service,
    this.invoice,
  });
  final String command;
  final HmsRecord record;
  final String? kind;
  final HmsRecord? service, invoice;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final fields = switch (command) {
      'request_correction' => ['receipt_number', 'invoice_number', 'amount'],
      'request_split' ||
      'abandon_draft' ||
      'void_invoice' => ['invoice_number', 'total', 'paid'],
      'add_charge' => [
        'description',
        'charge_date',
        'quantity',
        'unit_price',
        'pricing',
        'tariff_version',
      ],
      'add_consultation_charge' => [
        'invoice_number',
        'booking',
        'existing_fee',
      ],
      'approve_billing' || 'reject_billing' => [
        'invoice_number',
        'receipt_number',
        'kind',
        'original_applied',
        'amount',
        'requester_name',
        'reason',
      ],
      'allocate_payment' => ['receipt_number', 'advance'],
      'remove_invoice_line' || 'set_discount' => [
        'invoice_number',
        'description',
        'unit_price',
        'quantity',
        'line_total',
      ],
      _ => const <String>[],
    };
    if (fields.isEmpty) return const SizedBox.shrink();
    final help = switch (command) {
      'request_correction' => switch (kind) {
        'credit' => 'Undo the allocation. The money stays with the patient as an advance for later allocation.',
        'refund' => 'Return cash to the patient. Record the payout when a second billing staff member approves it.',
        'reversal' => 'Correct money recorded in error. This reduces recorded receipts without a cash payout.',
        _ => 'Choose how to correct the payment. A different billing staff member must approve it.',
      },
      'request_split' => 'An additional draft is created only after a different billing staff member approves.',
      'abandon_draft' => 'Keep the history and release these charges. This draft cannot be issued afterwards.',
      'approve_billing' => switch (r.text('kind')) {
        'credit' => 'This restores the amount to the patient’s available advance and increases the invoice balance.',
        'refund' => 'Confirm the cash payout. This posts the refund and increases the invoice balance.',
        'reversal' => 'Confirm the receipt entry was incorrect. This reduces net receipts and increases the invoice balance.',
        'split' => 'This creates a separate draft for the same visit. The one visit fee rule still applies.',
        _ => '',
      },
      'reject_billing' => 'The request will close without posting a correction or creating another draft.',
      'add_consultation_charge' => 'Only one consultation or follow-up fee is allowed across all bills for this visit.',
      'add_charge' => 'The price is fixed when added. A reissue keeps the original billed price.',
      _ => '',
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xffedf7f4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final field in fields)
            if (r.text(field).isNotEmpty || field == 'existing_fee')
              Text(
                '${field == 'amount' && command == 'request_correction' ? 'Still applied' : careFieldLabel(field)}   ${r.text(field).isEmpty ? 'None' : careValue(field, r.text(field))}',
              ),
          if (invoice != null)
            Text('Draft   ${invoice!.text('invoice_number')}'),
          if (service != null) ...[
            Text(
              'Proposed fee   ${service!.text('name')} · ${pkr(service!.text('price'))}',
            ),
            Text(service!.text('pricing')),
          ],
          if (help.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(help, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

class VisitBillingPreview extends StatefulWidget {
  const VisitBillingPreview(
    this.gateway,
    this.id, {
    required this.onReady,
    super.key,
  });
  final DataGateway gateway;
  final String id;
  final ValueChanged<List<HmsRecord>> onReady;
  @override
  State<VisitBillingPreview> createState() => _VisitBillingPreviewState();
}

class _VisitBillingPreviewState extends State<VisitBillingPreview> {
  List<HmsRecord>? drafts, charges;
  String? error;
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final results = await Future.wait([
      loadReviewRows(widget.gateway, 'finance', 'invoice_dues', {
        'encounter_id': widget.id,
        'status': 'draft',
      }),
      loadReviewRows(widget.gateway, 'finance', 'unbilled_charges', {
        'encounter_id': widget.id,
      }),
    ]);
    if (!mounted) return;
    for (final r in results) {
      if (r is AppFailure<List<HmsRecord>>) {
        setState(() => error = r.message);
        return;
      }
    }
    setState(() {
      drafts = (results[0] as AppSuccess<List<HmsRecord>>).data;
      charges = (results[1] as AppSuccess<List<HmsRecord>>).data;
    });
    widget.onReady(drafts!);
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return TextButton.icon(
        onPressed: () {
          setState(() => error = null);
          _read();
        },
        icon: const Icon(Icons.refresh),
        label: Text('$error Retry billing lookup'),
      );
    }
    if (charges == null) return const LinearProgressIndicator();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (drafts!.isNotEmpty) ...[
          const Text(
            'Existing drafts',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final r in drafts!)
            Text('${r.text('invoice_number')} · ${pkr(r.text('total'))}'),
          const Text(
            'Resume the earliest open draft. To choose another draft or request a split, use Invoices.',
          ),
          const SizedBox(height: 12),
        ],
        const Text(
          'Outstanding charges',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        if (charges!.isEmpty)
          const Text('No unbilled services or final bed days.'),
        for (final r in charges!)
          Text(
            '${r.text('description')} · ${r.text('quantity')} × ${pkr(r.text('unit_price'))}',
          ),
      ],
    );
  }
}

class BedCheckout extends StatefulWidget {
  const BedCheckout(this.gateway, this.id, {super.key});
  final DataGateway gateway;
  final String id;
  @override
  State<BedCheckout> createState() => _BedCheckoutState();
}

class _BedCheckoutState extends State<BedCheckout> {
  late final read = widget.gateway.list(
    'patient',
    'checkout_bed',
    filters: {'id': widget.id},
  );
  @override
  Widget build(BuildContext context) =>
      FutureBuilder<AppResult<List<HmsRecord>>>(
        future: read,
        builder: (context, snapshot) {
          final result = snapshot.data;
          final rate =
              result is AppSuccess<List<HmsRecord>> && result.data.isNotEmpty
              ? result.data.first.text('unit_price')
              : '';
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              [
                if (rate.isNotEmpty)
                  'Provisional bed day · ${pkr(rate)}. This is an estimate.',
                if (result is AppFailure<List<HmsRecord>>)
                  'Bed estimate unavailable.',
                'Billing reconciles the highest occupied rate after midnight in Karachi. A reservation alone has no charge.',
              ].join(' '),
            ),
          );
        },
      );
}
