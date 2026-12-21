import 'package:flutter/material.dart';

import '../core/repositories/schema_repository.dart';
import 'catalog.dart';

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'critical' ||
      'critical_low' ||
      'critical_high' ||
      'cancelled' ||
      'no_show' ||
      'void' ||
      'rejected' ||
      'known' => Colors.red.shade800,
      'completed' ||
      'released' ||
      'paid' ||
      'available' ||
      'none_known' => Colors.green.shade800,
      'pending' ||
      'verified' ||
      'due' ||
      'overdue' ||
      'maintenance' => Colors.orange.shade900,
      'called' ||
      'in_progress' ||
      'in_consultation' ||
      'collected' ||
      'admitted' ||
      'occupied' => Colors.blue.shade800,
      _ => Colors.blueGrey.shade700,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        humanLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class PatientBanner extends StatelessWidget {
  const PatientBanner(this.patient, {super.key});
  final HmsRecord patient;
  @override
  Widget build(BuildContext context) {
    final details = [
      patient.text('mr_number'),
      humanLabel(patient.text('gender')),
      humanLabel(patient.text('type')),
    ];
    final birth = DateTime.tryParse(patient.text('date_of_birth'));
    if (birth != null) {
      final today = DateTime.now().toUtc().add(const Duration(hours: 5));
      var age = today.year - birth.year;
      if (today.month < birth.month ||
          (today.month == birth.month && today.day < birth.day)) {
        age--;
      }
      if (age >= 0) details.add('$age years');
    }
    if (patient.text('token_number').isNotEmpty) {
      details.add('Token ${patient.text('token_number')}');
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            patient.text('full_name'),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(details.where((v) => v.isNotEmpty).join(' / ')),
          if (patient.text('allergy_status').isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Allergies:'),
                StatusChip(patient.text('allergy_status')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
