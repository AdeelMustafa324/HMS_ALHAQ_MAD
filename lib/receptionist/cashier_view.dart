import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/app_result.dart';
import '../core/repositories/receptionist_repository.dart';

class CashierView extends StatefulWidget {
  const CashierView({super.key});
  @override
  State<CashierView> createState() => _CashierState();
}

class _CashierState extends State<CashierView> {
  final repo = const ReceptionistRepository();
  String search = '';
  late Future<List<Map<String, dynamic>>> rows = repo.cashierInvoices(search);
  void reload() => setState(() => rows = repo.cashierInvoices(search));

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          decoration: InputDecoration(
            labelText: 'Invoice or medical record number',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Search invoices',
              onPressed: reload,
              icon: const Icon(Icons.search),
            ),
          ),
          onChanged: (v) => search = v.trim(),
          onSubmitted: (_) => reload(),
        ),
      ),
      Expanded(
        child: FutureBuilder(
          future: rows,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: TextButton(
                  onPressed: reload,
                  child: Text('${userFriendlyError(snapshot.error!)}  Retry'),
                ),
              );
            }
            final invoices = snapshot.data ?? [];
            if (invoices.isEmpty) {
              return const Center(child: Text('No invoices found'));
            }
            return ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: invoices.length,
              itemBuilder: (context, index) {
                final bill = invoices[index];
                return CashierInvoiceCard(
                  bill: bill,
                  onOpen: () async {
                    final receipt = await showDialog<String>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _Settlement(bill: bill),
                    );
                    if (receipt != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Receipt $receipt')),
                      );
                      reload();
                    }
                  },
                );
              },
            );
          },
        ),
      ),
    ],
  );
}

class CashierInvoiceCard extends StatelessWidget {
  const CashierInvoiceCard({
    super.key,
    required this.bill,
    required this.onOpen,
  });
  final Map<String, dynamic> bill;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, size) {
          final identity = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${bill['full_name']}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                "${bill['medical_record_number']} · ${bill['invoice_number']}",
              ),
            ],
          );
          final amounts = Text(
            "Total Rs. ${bill['total']}\nCollected Rs. ${bill['collected']}\nBalance Rs. ${bill['balance']}",
          );
          final action = OutlinedButton(
            onPressed: bill['status'] == 'void' ? null : onOpen,
            child: Text(bill['status'] == 'void' ? 'Void' : 'Manage bill'),
          );
          if (size.maxWidth < 540) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [identity, const SizedBox(height: 8), amounts, action],
            );
          }
          return Row(
            children: [
              Expanded(child: identity),
              amounts,
              const SizedBox(width: 16),
              action,
            ],
          );
        },
      ),
    ),
  );
}

class _Settlement extends StatefulWidget {
  const _Settlement({required this.bill});
  final Map<String, dynamic> bill;
  @override
  State<_Settlement> createState() => _SettlementState();
}

class _SettlementState extends State<_Settlement> {
  late final history = const ReceptionistRepository().listInvoiceReceipts(
    widget.bill['id'] as String,
  );
  final random = Random.secure();
  late final keyValue = base64UrlEncode(
    List.generate(16, (_) => random.nextInt(256)),
  );
  String kind = 'payment', method = 'cash', amount = '';
  String description = '';
  String? error;
  bool saving = false;
  Future<void> save() async {
    if (saving) return;
    if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(amount) ||
        double.parse(amount) <= 0) {
      setState(
        () => error = 'Enter a positive amount with up to two decimal places.',
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final receipt = kind == 'charge'
          ? await const ReceptionistRepository().addCharge(
              widget.bill['id'] as String,
              keyValue,
              description,
              amount,
            )
          : await const ReceptionistRepository().settleInvoice(
              widget.bill['id'] as String,
              keyValue,
              kind,
              amount,
              method,
            );
      if (mounted) Navigator.pop(context, receipt);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = userFriendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text('${widget.bill['invoice_number']}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "${widget.bill['full_name']} · Balance Rs. ${widget.bill['balance']}",
            ),
            ExpansionTile(
              title: const Text('Receipt history'),
              children: [
                FutureBuilder(
                  future: history,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return const Text('Receipt history unavailable.');
                    if (!snapshot.hasData)
                      return const LinearProgressIndicator();
                    if (snapshot.data!.isEmpty)
                      return const Text('No receipts recorded.');
                    return Column(
                      children: [
                        for (final row in snapshot.data!)
                          ListTile(
                            title: Text(
                              "${row['event_type']} · Rs. ${row['amount']}",
                            ),
                            subtitle: SelectableText(
                              "${row['payment_mode']} · ${row['status']}\n${row['paid_at']}\n${row['id']}",
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: kind,
              decoration: const InputDecoration(labelText: 'Transaction'),
              items: [
                const DropdownMenuItem(
                  value: 'payment',
                  child: Text('Payment'),
                ),
                const DropdownMenuItem(value: 'refund', child: Text('Refund')),
                if (widget.bill['status'] == 'unpaid')
                  const DropdownMenuItem(
                    value: 'charge',
                    child: Text('Manual charge'),
                  ),
              ],
              onChanged: saving ? null : (v) => setState(() => kind = v!),
            ),
            if (kind == 'charge')
              TextField(
                enabled: !saving,
                decoration: const InputDecoration(
                  labelText: 'Medicine or service description',
                ),
                maxLength: 200,
                onChanged: (v) => description = v.trim(),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Method'),
                items: [
                  for (final m in ['cash', 'card', 'bank_transfer'])
                    DropdownMenuItem(
                      value: m,
                      child: Text(m.replaceAll('_', ' ')),
                    ),
                ],
                onChanged: saving ? null : (v) => setState(() => method = v!),
              ),
            TextField(
              enabled: !saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount (Rs.)',
                errorText: error,
                errorMaxLines: 4,
              ),
              onChanged: (v) => amount = v.trim(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(saving ? 'Saving…' : 'Record $kind'),
        ),
      ],
    ),
  );
}
