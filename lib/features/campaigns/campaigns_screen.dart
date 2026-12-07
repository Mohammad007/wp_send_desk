import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/widgets/premium.dart';
import '../../core/widgets/status_pill.dart';
import 'campaign_editor_screen.dart';
import 'campaign_models.dart';
import 'campaign_progress_screen.dart';
import 'campaign_scheduler.dart';

class CampaignsScreen extends ConsumerStatefulWidget {
  const CampaignsScreen({super.key});

  @override
  ConsumerState<CampaignsScreen> createState() => _CampaignsScreenState();
}

class _CampaignsScreenState extends ConsumerState<CampaignsScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Live progress while a campaign is sending (possibly in background).
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      final list = ref.read(campaignsProvider).valueOrNull ?? const [];
      if (list.any(
        (c) =>
            c.status == CampaignStatus.running ||
            (c.status == CampaignStatus.scheduled &&
                c.scheduledAt.isBefore(DateTime.now())),
      )) {
        ref.invalidate(campaignsProvider);
        ref.invalidate(sendBatchesProvider);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _cancel(Campaign c) async {
    await ref.read(campaignRepositoryProvider).cancel(c.id);
    await CampaignScheduler.cancel(c.id);
    ref.invalidate(campaignsProvider);
  }

  Future<void> _delete(Campaign c) async {
    await CampaignScheduler.cancel(c.id);
    await ref.read(campaignRepositoryProvider).delete(c.id);
    ref.invalidate(campaignsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(campaignsProvider);
    final fmt = DateFormat('d MMM yyyy, h:mm a');

    return Scaffold(
      appBar: AppBar(title: const Text('Campaigns')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CampaignEditorScreen()),
        ),
        icon: const Icon(Icons.campaign_outlined),
        label: const Text('New campaign'),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.campaign_rounded,
              title: 'No campaigns yet',
              message:
                  'Send a text or poster to one number, many numbers '
                  'or a group, now or at a scheduled time.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(campaignsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final c = list[i];
                final tone = switch (c.status) {
                  CampaignStatus.completed => PillTone.success,
                  CampaignStatus.running => PillTone.success,
                  CampaignStatus.scheduled => PillTone.neutral,
                  CampaignStatus.cancelled => PillTone.neutral,
                  CampaignStatus.withIssues => PillTone.warning,
                  CampaignStatus.failed => PillTone.warning,
                };
                final total = c.pendingContactIds == null
                    ? null
                    : c.sentCount + c.failedCount + c.pendingContactIds!.length;
                return GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CampaignProgressScreen(campaignId: c.id),
                    ),
                  ),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  c.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              StatusPill(label: c.status.label, tone: tone),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${c.kind.label} · ${c.target.label} · '
                            '${c.status == CampaignStatus.scheduled ? 'Starts' : 'Started'} '
                            '${fmt.format(c.startedAt ?? c.scheduledAt)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (c.messageText.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              c.messageText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          if (total != null && total > 0) ...[
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: (c.sentCount + c.failedCount) / total,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sent ${c.sentCount} · Failed/skipped ${c.failedCount}'
                              ' · Left ${c.pendingContactIds!.length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          if (c.lastError != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              c.lastError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          Align(
                            alignment: Alignment.centerRight,
                            child: c.status.isFinished
                                ? TextButton.icon(
                                    onPressed: () => _delete(c),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                    ),
                                    label: const Text('Delete'),
                                  )
                                : TextButton.icon(
                                    onPressed: () => _cancel(c),
                                    icon: const Icon(
                                      Icons.stop_circle_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      c.status == CampaignStatus.running
                                          ? 'Stop'
                                          : 'Cancel',
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
