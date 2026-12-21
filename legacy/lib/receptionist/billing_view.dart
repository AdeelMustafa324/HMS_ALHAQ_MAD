// Live invoice management backed by public.invoices.
import 'package:flutter/material.dart';

import '../admin/models/admin_record_definition.dart';
import 'live_records_view.dart';
import 'cashier_view.dart';

class BillingView extends StatelessWidget {
  const BillingView({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: 'Cashier'),
            Tab(text: 'Invoices'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              CashierView(),
              ReceptionistLiveRecordsView(
                definition: AdminRecordDefinition(
                  title: 'Billing & Invoice',
                  description: 'Live invoices and payment status.',
                  table: 'invoices',
                  orderBy: 'issued_at',
                  columns: {
                    'invoice_number': 'Invoice',
                    'patient_id': 'Patient',
                    'subtotal': 'Subtotal',
                    'discount': 'Discount',
                    'total': 'Total',
                    'invoice_items': 'Charges',
                    'status': 'Status',
                    'issued_at': 'Issued',
                  },
                  fields: [
                    AdminRecordField(
                      name: 'invoice_number',
                      label: 'Invoice number',
                    ),
                    AdminRecordField(name: 'patient_id', label: 'Patient UUID'),
                    AdminRecordField(
                      name: 'subtotal',
                      label: 'Subtotal',
                      numeric: true,
                      initialValue: '0',
                    ),
                    AdminRecordField(
                      name: 'discount',
                      label: 'Discount',
                      numeric: true,
                      initialValue: '0',
                    ),
                    AdminRecordField(
                      name: 'total',
                      label: 'Total',
                      numeric: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
