import '../app_result.dart';
import 'schema_repository.dart';

/// Header, totals and the full line set must come from one authorized read.
Future<AppResult<HmsRecord>> readBillingDocument(
  DataGateway gateway,
  String id, {
  bool receipt = false,
  bool draft = false,
}) async {
  final data = await gateway.list(
    'finance',
    receipt ? 'receipt_review' : 'invoice_review',
    filters: {'id': id},
  );
  if (data is AppFailure<List<HmsRecord>>) return AppFailure(data.message);
  final records = (data as AppSuccess<List<HmsRecord>>).data;
  if (records.length != 1 || records.single.id != id) {
    return const AppFailure(
      'Billing record unavailable. Refresh the list and check your access.',
    );
  }
  final record = records.single;
  final rows = record.values[receipt ? 'allocations' : 'lines'];
  final reference = record.text(receipt ? 'receipt_number' : 'invoice_number');
  final prefix = receipt ? 'RCPT-' : 'INV-';
  if (!reference.startsWith(prefix) ||
      !RegExp(r'^[0-9]{1,19}$').hasMatch(reference.substring(prefix.length)) ||
      !record.hasPatientIdentity ||
      rows is! List ||
      rows.any((v) => v is! Map) ||
      num.tryParse(record.text(receipt ? 'amount' : 'total'))?.isFinite !=
          true) {
    return const AppFailure(
      'The billing record is incomplete. Refresh and retry.',
    );
  }
  if (!receipt) {
    if (draft &&
        (record.text('status') != 'draft' ||
            (int.tryParse(record.text('draft_revision')) ?? 0) < 1)) {
      return const AppFailure(
        'This draft is no longer available. Refresh invoices.',
      );
    }
    if (!draft && !const {'issued', 'void'}.contains(record.text('status'))) {
      return const AppFailure('Only issued or void invoices can be printed.');
    }
  }
  return AppSuccess(record);
}

List<HmsRecord> billingLines(HmsRecord document, {bool receipt = false}) => [
  for (final line in document.values[receipt ? 'allocations' : 'lines'] as List)
    HmsRecord(Map<String, dynamic>.from(line as Map)),
];
