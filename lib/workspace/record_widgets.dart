import 'package:flutter/material.dart';

import '../core/repositories/schema_repository.dart';
import 'catalog.dart';

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final base = switch (status.toLowerCase()) {
      'emergency' ||
      'stat' ||
      'review triage' ||
      'unassigned emergency' ||
      'reported allergy, details pending' ||
      'unknown, review needed' ||
      'overdue' => const Color(0xffac2038),
      'urgent' ||
      'maintenance' ||
      'ward inactive' ||
      'room inactive' ||
      'reserved' ||
      'needs nurse' ||
      'needs_assignment' ||
      'recollection required' ||
      'follow-up pending' ||
      'review_pending' ||
      'no time set' ||
      'requested' ||
      'declined' => const Color(0xff924600),
      'waiting' ||
      'in service' ||
      'open' ||
      'routine' ||
      'scheduled' ||
      'accepted' => const Color(0xff12578b),
      'replied' || 'signed' || 'booked' || 'closed' => const Color(0xff12634c),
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
      'pending' || 'verified' || 'due' => const Color(0xff924600),
      'called' ||
      'in_progress' ||
      'in_consultation' ||
      'collected' ||
      'admitted' ||
      'occupied' => Colors.blue.shade800,
      _ => Colors.blueGrey.shade700,
    };
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    final color = dark ? Color.lerp(base, Colors.white, .72)! : base;
    final icon = switch (status.toLowerCase()) {
      'critical' || 'critical_low' || 'critical_high' => Icons.report_outlined,
      'known' => Icons.health_and_safety_outlined,
      'stat' ||
      'emergency' ||
      'unassigned emergency' => Icons.emergency_outlined,
      'urgent' ||
      'review triage' ||
      'unknown, review needed' ||
      'reported allergy, details pending' => Icons.warning_amber_rounded,
      'overdue' => Icons.alarm_on_outlined,
      'maintenance' => Icons.build_outlined,
      'ward inactive' || 'room inactive' => Icons.block,
      'occupied' => Icons.bed_outlined,
      'routine' => Icons.circle_outlined,
      'scheduled' || 'reserved' || 'waiting' => Icons.schedule_rounded,
      'available' || 'completed' || 'booked' => Icons.check_circle_outline,
      'needs nurse' => Icons.person_add_alt_1_outlined,
      _ => null,
    };
    final label = statusLabel(status);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: contrast
              ? (dark ? Colors.black : Colors.white)
              : color.withValues(alpha: .09),
          border: contrast ? Border.all(color: color) : null,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              if (icon != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: Icon(icon, color: color, size: 15),
                  ),
                ),
              TextSpan(text: label),
            ],
          ),
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

bool isQueuedVisit(HmsRecord row) =>
    row.text('type') != 'ipd' &&
    row.text('status') == 'open' &&
    const {'waiting', 'called'}.contains(row.text('queue_status'));

class PatientBanner extends StatelessWidget {
  const PatientBanner(this.patient, {super.key, this.compact = false});
  final bool compact;
  final HmsRecord patient;
  @override
  Widget build(BuildContext context) {
    final details = [
      patient.mrNumber,
      if (!compact) humanLabel(patient.text('gender')),
      humanLabel(patient.text('type')),
    ];
    final birth = DateTime.tryParse(patient.text('date_of_birth'));
    if (!compact && birth != null) {
      final today = DateTime.now().toUtc().add(const Duration(hours: 5));
      var age = today.year - birth.year;
      if (today.month < birth.month ||
          (today.month == birth.month && today.day < birth.day)) {
        age--;
      }
      if (age >= 0) details.add('$age years');
    }
    if (patient.text('token_number').isNotEmpty &&
        patient.text('type') != 'ipd' &&
        (!compact || isQueuedVisit(patient))) {
      details.add('Token ${patient.text('token_number')}');
    }
    if (!compact && patient.text('type').isNotEmpty) {
      final start = DateTime.tryParse(patient.text('started_at'));
      if (start != null) {
        final local = start
            .toUtc()
            .add(const Duration(hours: 5))
            .toIso8601String();
        details.add(
          'Visit ${local.substring(0, 10)} ${local.substring(11, 16)} Karachi',
        );
      }
    }
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: compact ? 6 : 16),
      padding: compact
          ? const EdgeInsets.only(right: 4)
          : const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: compact
            ? Colors.transparent
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xff173149)
            : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            patient.patientName,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
          ),
          const SizedBox(height: 6),
          Text(details.where((v) => v.isNotEmpty).join(' · ')),
          if (patient.values['triage_review'] == true)
            const StatusChip('Review triage'),
          if (patient.text('allergy_status').isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Allergies:'),
                StatusChip(
                  patient.values['allergy_pending'] == true
                      ? 'Reported allergy, details pending'
                      : patient.values['allergy_review'] == true
                      ? 'Unknown, review needed'
                      : patient.text('allergy_status'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
