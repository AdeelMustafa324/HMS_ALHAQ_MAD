// Realtime token queue sourced from public.encounters.
import 'package:flutter/material.dart';

import '../core/repositories/receptionist_repository.dart';

class TokenQueueView extends StatefulWidget {
  const TokenQueueView({super.key});

  @override
  State<TokenQueueView> createState() => _TokenQueueViewState();
}

class _TokenQueueViewState extends State<TokenQueueView> {
  final ReceptionistRepository _repository = const ReceptionistRepository();
  int _retryIndex = 0;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Map<String, dynamic>>>(
    key: ValueKey(_retryIndex),
    stream: _repository.watchTokenQueue(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Unable to load the live token queue.'),
              TextButton(
                onPressed: () => setState(() => _retryIndex++),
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
      final encounters = (snapshot.data ?? const <Map<String, dynamic>>[])
          .where(
            (row) =>
                row['encounter_type'] == 'opd' ||
                row['encounter_type'] == 'emergency',
          )
          .toList();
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
              _QueueMetric(title: 'Total Tokens Today', value: '${encounters.length}'),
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
                  title: Text('Patient ${row['patient_id'] ?? '—'}'),
                  subtitle: Text(
                    'Doctor ${row['doctor_id'] ?? 'unassigned'} · ${row['started_at'] ?? ''}',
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
