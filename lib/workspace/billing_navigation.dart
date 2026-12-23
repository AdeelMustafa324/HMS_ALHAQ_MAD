part of 'workspace_shell.dart';

extension _BillingNavigation on _WorkspaceShellState {
  WorkAction _billingAction(String command) => pages
      .where((page) => page.schema == 'finance')
      .expand((page) => page.actions)
      .firstWhere((a) => a.command == command);

  Future<void> _bedDay(HmsRecord row) async {
    final visit = await _find(
      'patient',
      'encounter_board',
      row.text('encounter_id'),
    );
    if (!mounted || visit == null || _leaving) return;
    final ready = row.values['provisional'] == false;
    final choice = await _choose(
      'Bed day · ${row.text('charge_date')}',
      visit,
      '${row.text('admission_label')}\n${row.text('charge_state')} · ${pkr(row.text('unit_price'))}\n'
          'Billing settles the highest occupied rate on ${row.text('reconcile_on')} after midnight in Karachi.',
      {
        if (ready && row.text('invoice_number').isEmpty)
          'bill': 'Create or resume draft',
        'invoices': 'Show admission invoices',
      },
    );
    if (!mounted || _leaving) return;
    if (choice == 'bill') {
      await _editCare(
        _billingAction('create_invoice'),
        schema: 'finance',
        pin: ('encounter_id', visit),
      );
    } else if (choice == 'invoices') {
      await _select(
        pages.indexWhere((p) => p.table == 'invoice_dues'),
        forVisit: visit,
      );
    }
  }

  Future<void> _invoiceSteps(String id) async {
    while (mounted && !_leaving && role == UserRole.billing) {
      final snapshot = await readBillingDocument(
        widget.gateway,
        id,
        draft: true,
      );
      if (!mounted || _leaving) return;
      if (snapshot is AppFailure<HmsRecord>) {
        _notice(snapshot.message);
        return;
      }
      final bill = (snapshot as AppSuccess<HmsRecord>).data;
      final lines = billingLines(bill);
      final result = await loadReviewRows(
        widget.gateway,
        'finance',
        'unbilled_charges',
        {'encounter_id': bill.text('encounter_id')},
      );
      if (!mounted || _leaving) return;
      if (result is AppFailure<List<HmsRecord>>) {
        _notice(result.message);
        return;
      }
      final outstanding = (result as AppSuccess<List<HmsRecord>>).data;
      final step = await showDialog<(String, HmsRecord?)>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Draft · ${bill.text('invoice_number')}'),
          content: SizedBox(
            width: 530,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PatientBanner(bill),
                  Text(bill.text('visit_label')),
                  Text('Booking   ${bill.text('booking')}'),
                  Text(
                    'Visit fee   ${bill.text('existing_fee').isEmpty ? 'None' : bill.text('existing_fee')}',
                  ),
                  const Divider(height: 24),
                  Text(
                    'Draft charges · ${pkr(bill.text('total'))}',
                    style: Theme.of(dialog).textTheme.titleMedium,
                  ),
                  if (lines.isEmpty) const Text('No lines yet.'),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${line.text('description')} · ${pkr(line.text('line_total'))}',
                          ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialog, (
                                  'set_discount',
                                  line,
                                )),
                                child: const Text('Set discount'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(dialog, (
                                  'remove_invoice_line',
                                  line,
                                )),
                                child: const Text('Remove line'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (bill.text('existing_fee').isEmpty)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(dialog, (
                        'add_consultation_charge',
                        bill,
                      )),
                      icon: const Icon(Icons.add),
                      label: const Text('Add consultation charge'),
                    ),
                  const Divider(height: 24),
                  Text(
                    'Outstanding charges',
                    style: Theme.of(dialog).textTheme.titleMedium,
                  ),
                  if (outstanding.isEmpty)
                    const Text('No outstanding services or final bed days.'),
                  for (final charge in outstanding)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(charge.text('description')),
                      subtitle: Text(
                        '${charge.text('quantity')} × ${pkr(charge.text('unit_price'))} · ${charge.text('pricing')}',
                      ),
                      trailing: const Icon(Icons.add_circle_outline),
                      onTap: () =>
                          Navigator.pop(dialog, ('add_charge', charge)),
                    ),
                  const Divider(height: 24),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () =>
                            Navigator.pop(dialog, ('request_split', bill)),
                        child: const Text('Request split invoice'),
                      ),
                      TextButton(
                        onPressed: () =>
                            Navigator.pop(dialog, ('abandon_draft', bill)),
                        child: const Text('Abandon draft'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: lines.isEmpty
                  ? null
                  : () => Navigator.pop(dialog, ('issue_invoice', bill)),
              child: const Text('Review and issue'),
            ),
          ],
        ),
      );
      if (!mounted || _leaving || step == null || role != UserRole.billing) {
        return;
      }
      final (command, row) = step;
      final isLine =
          command == 'set_discount' || command == 'remove_invoice_line';
      final saved = await _editCare(
        _billingAction(command),
        schema: 'finance',
        record: isLine
            ? HmsRecord({...bill.values, ...row!.values, 'invoice_id': id})
            : row,
        pin: command == 'add_charge' ? ('invoice_id', bill) : null,
        continueFlow: false,
      );
      if (saved &&
          const {
            'abandon_draft',
            'issue_invoice',
            'request_split',
          }.contains(command)) {
        return;
      }
    }
  }
}
