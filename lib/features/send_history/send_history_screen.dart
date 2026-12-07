import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/widgets/premium.dart';
import '../../core/widgets/status_pill.dart';
import 'batch_detail_screen.dart';

class SendHistoryScreen extends ConsumerStatefulWidget {
  const SendHistoryScreen({super.key});

  @override
  ConsumerState<SendHistoryScreen> createState() => _SendHistoryScreenState();
}

class _SendHistoryScreenState extends ConsumerState<SendHistoryScreen> {
  String _statusFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final batchesAsync = ref.watch(sendBatchesProvider);
    final fmt = DateFormat('MMM d, y · HH:mm');

    return Scaffold(
      appBar: AppBar(title: const Text('Send History')),
      body: batchesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading history: $e')),
        data: (batches) {
          final filtered = batches.where((b) {
            if (_statusFilter == 'all') return true;
            return b.status == _statusFilter;
          }).toList();

          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('All'),
                      selected: _statusFilter == 'all',
                      onSelected: (_) => setState(() => _statusFilter = 'all'),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Completed'),
                      selected: _statusFilter == 'completed',
                      onSelected: (_) =>
                          setState(() => _statusFilter = 'completed'),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('With issues'),
                      selected: _statusFilter == 'with_issues',
                      onSelected: (_) =>
                          setState(() => _statusFilter = 'with_issues'),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Stopped'),
                      selected: _statusFilter == 'stopped',
                      onSelected: (_) =>
                          setState(() => _statusFilter = 'stopped'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(
                        icon: Icons.outbox_rounded,
                        title: 'Nothing sent yet',
                        message: 'Your sent batches and campaigns appear here.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final batch = filtered[index];
                          final pill = switch (batch.status) {
                            'completed' => const StatusPill(
                              label: 'Completed',
                              tone: PillTone.success,
                            ),
                            'stopped' => const StatusPill(
                              label: 'Stopped',
                              tone: PillTone.warning,
                            ),
                            _ => const StatusPill(
                              label: 'With Issues',
                              tone: PillTone.warning,
                            ),
                          };
                          return Card(
                            child: ListTile(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        BatchDetailScreen(batch: batch),
                                  ),
                                );
                              },
                              leading: const CircleAvatar(
                                child: Icon(Icons.outbox_outlined),
                              ),
                              title: Text(
                                batch.templateName.isNotEmpty
                                    ? batch.templateName
                                    : 'Demo Free-form Batch',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${fmt.format(batch.createdAt)} · ${batch.totalCount} recipients',
                              ),
                              trailing: pill,
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
