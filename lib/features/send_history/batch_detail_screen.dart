import 'package:flutter/material.dart';

import '../../core/utils/downloads_saver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/status_pill.dart';
import '../compose/compose_screen.dart';
import 'send_models.dart';

class BatchDetailScreen extends ConsumerStatefulWidget {
  const BatchDetailScreen({super.key, required this.batch});

  final SendBatch batch;

  @override
  ConsumerState<BatchDetailScreen> createState() => _BatchDetailScreenState();
}

class _BatchDetailScreenState extends ConsumerState<BatchDetailScreen> {
  AttemptStatus? _filterStatus;

  Future<void> _exportCsv(List<SendAttempt> attempts) async {
    final csv = SendBatch.exportSafeCsv(attempts);
    try {
      final saved = await DownloadsSaver.saveCsv(
        fileName: DownloadsSaver.timestampedName(
          'batch_${widget.batch.id.substring(0, 8)}',
          'csv',
        ),
        csv: csv,
      );
      if (!mounted || saved == null) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Saved to $saved')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save CSV: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(sendRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Batch Details'),
        actions: [
          IconButton(
            tooltip: 'Export safe CSV',
            onPressed: () async {
              final attempts = await repo.getAttemptsForBatch(widget.batch.id);
              await _exportCsv(attempts);
            },
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: FutureBuilder<List<SendAttempt>>(
        future: repo.getAttemptsForBatch(widget.batch.id),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final attempts = snap.data!;
          final acceptedCount = attempts
              .where((a) => a.status == AttemptStatus.accepted)
              .length;
          final rejectedCount = attempts
              .where((a) => a.status == AttemptStatus.rejected)
              .length;
          final unknownCount = attempts
              .where((a) => a.status == AttemptStatus.unknown)
              .length;
          final skippedCount = attempts
              .where((a) => a.status == AttemptStatus.skipped)
              .length;
          final pendingCount = attempts
              .where((a) => a.status == AttemptStatus.pending)
              .length;

          final retryableCount = rejectedCount + pendingCount;
          final filtered = _filterStatus == null
              ? attempts
              : attempts.where((a) => a.status == _filterStatus).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        _CountRow('Accepted by WhatsApp', acceptedCount),
                        const Divider(height: 16),
                        _CountRow('Rejected', rejectedCount),
                        const Divider(height: 16),
                        _CountRow('Unknown', unknownCount),
                        const Divider(height: 16),
                        _CountRow(
                          'Skipped / Unsent',
                          skippedCount + pendingCount,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('All (${attempts.length})'),
                      selected: _filterStatus == null,
                      onSelected: (_) => setState(() => _filterStatus = null),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Accepted ($acceptedCount)'),
                      selected: _filterStatus == AttemptStatus.accepted,
                      onSelected: (_) => setState(
                        () => _filterStatus = AttemptStatus.accepted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Rejected ($rejectedCount)'),
                      selected: _filterStatus == AttemptStatus.rejected,
                      onSelected: (_) => setState(
                        () => _filterStatus = AttemptStatus.rejected,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Unknown ($unknownCount)'),
                      selected: _filterStatus == AttemptStatus.unknown,
                      onSelected: (_) =>
                          setState(() => _filterStatus = AttemptStatus.unknown),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final a = filtered[index];
                    final pill = switch (a.status) {
                      AttemptStatus.accepted => const StatusPill(
                        label: 'Accepted by WhatsApp',
                        tone: PillTone.success,
                      ),
                      AttemptStatus.rejected => const StatusPill(
                        label: 'Rejected',
                        tone: PillTone.error,
                      ),
                      AttemptStatus.unknown => const StatusPill(
                        label: 'Unknown',
                        tone: PillTone.neutral,
                      ),
                      AttemptStatus.skipped => const StatusPill(
                        label: 'Skipped',
                        tone: PillTone.warning,
                      ),
                      AttemptStatus.pending => const StatusPill(
                        label: 'Unsent',
                        tone: PillTone.neutral,
                      ),
                      AttemptStatus.inProgress => const StatusPill(
                        label: 'In progress',
                        tone: PillTone.info,
                      ),
                    };

                    return Card(
                      child: ListTile(
                        title: Text(a.recipientName),
                        subtitle: Text(
                          '${a.recipientPhone}'
                          '${a.metaMessageId != null ? "\nID: ${a.metaMessageId}" : ""}'
                          '${a.errorMessage != null ? "\n${a.errorMessage}" : ""}',
                        ),
                        trailing: pill,
                      ),
                    );
                  },
                ),
              ),
              if (retryableCount > 0)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ComposeScreen(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        'Start Fresh Retry ($retryableCount rejected/unsent)',
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow(this.label, this.count);

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text('$count', style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}
