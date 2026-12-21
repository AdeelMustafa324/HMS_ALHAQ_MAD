// Realtime token queue sourced from public.encounters.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/repositories/receptionist_repository.dart';

List<Map<String, dynamic>> activeTokenEncountersForToday(
  Iterable<Map<String, dynamic>> rows, {
  required DateTime now,
}) {
  final hospitalNow = now.toUtc().add(const Duration(hours: 5));
  return rows.where((row) {
    if (!const {'waiting', 'in_consultation'}.contains(row['status']) ||
        !const {'opd', 'emergency'}.contains(row['encounter_type'])) {
      return false;
    }
    final startedAt = DateTime.tryParse(row['started_at']?.toString() ?? '');
    if (startedAt == null) return false;
    final hospitalStartedAt = startedAt.toUtc().add(const Duration(hours: 5));
    return hospitalStartedAt.year == hospitalNow.year &&
        hospitalStartedAt.month == hospitalNow.month &&
        hospitalStartedAt.day == hospitalNow.day;
  }).toList();
}

class TokenQueueView extends StatefulWidget {
  const TokenQueueView({super.key});

  @override
  State<TokenQueueView> createState() => _TokenQueueViewState();
}

class _TokenQueueViewState extends State<TokenQueueView> {
  final ReceptionistRepository _repository = const ReceptionistRepository();
  int _retryIndex = 0;
  Timer? _midnight;
  late Stream<List<Map<String, dynamic>>> _queue;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    const offset = Duration(hours: 5);
    final now = DateTime.now().toUtc();
    final local = now.add(offset);
    final start = DateTime.utc(
      local.year,
      local.month,
      local.day,
    ).subtract(offset);
    _queue = _repository.watchTokenQueue(start);
    _retryIndex++;
    _midnight?.cancel();
    _midnight = Timer(
      start.add(const Duration(days: 1)).difference(now),
      () => setState(_subscribe),
    );
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<List<Map<String, dynamic>>>(
    key: ValueKey(_retryIndex),
    stream: _queue,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Unable to load the live token queue.'),
              TextButton(
                onPressed: () => setState(_subscribe),
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final encounters = activeTokenEncountersForToday(
        snapshot.data ?? const <Map<String, dynamic>>[],
        now: DateTime.now(),
      );
      final waiting = encounters
          .where((row) => row['status'] == 'waiting')
          .length;
      final consulting = encounters
          .where((row) => row['status'] == 'in_consultation')
          .length;
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            "Today's Active Token Queue",
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              _QueueMetric(
                title: 'Total Tokens Today',
                value: '${encounters.length}',
              ),
              _QueueMetric(title: 'Waiting', value: '$waiting'),
              _QueueMetric(title: 'In Consultation', value: '$consulting'),
            ],
          ),
          const SizedBox(height: 20),
          if (encounters.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No records yet')),
              ),
            )
          else
            ...encounters.map(
              (row) => Card(
                child: ListTile(
                  leading: Text(
                    row['token_number']?.toString() ?? '—',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  title: Text(
                    "${row['patient_name']} · ${row['medical_record_number']}",
                  ),
                  subtitle: Text(
                    'Doctor ${row['doctor_name'] ?? 'unassigned'} · ${row['started_at'] ?? ''}',
                  ),
                  trailing: Chip(
                    label: Text(
                      (row['status'] ?? '').toString().replaceAll('_', ' '),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _QueueMetric extends StatelessWidget {
  const _QueueMetric({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineMedium),
          ],
        ),
      ),
    ),
  );
}
