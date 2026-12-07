import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import 'campaign_models.dart';

/// Live progress of a campaign that sends in the background. Leaving this
/// screen, or the app, does not stop sending.
class CampaignProgressScreen extends ConsumerStatefulWidget {
  const CampaignProgressScreen({super.key, required this.campaignId});

  final String campaignId;

  @override
  ConsumerState<CampaignProgressScreen> createState() =>
      _CampaignProgressScreenState();
}

class _CampaignProgressScreenState
    extends ConsumerState<CampaignProgressScreen> {
  Campaign? _campaign;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final c = await ref
        .read(campaignRepositoryProvider)
        .getById(widget.campaignId);
    if (!mounted) return;
    setState(() => _campaign = c);
    if (c != null && _isFinal(c.status)) {
      _poll?.cancel();
      ref.invalidate(campaignsProvider);
      ref.invalidate(sendBatchesProvider);
    }
  }

  bool _isFinal(CampaignStatus s) =>
      s == CampaignStatus.completed ||
      s == CampaignStatus.withIssues ||
      s == CampaignStatus.failed ||
      s == CampaignStatus.cancelled;

  Future<void> _stop() async {
    await ref.read(campaignRepositoryProvider).cancel(widget.campaignId);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = _campaign;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sending')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final pending = c.pendingContactIds?.length ?? c.targetContactIds.length;
    final done = c.sentCount + c.failedCount;
    final total = done + pending;
    final progress = total == 0 ? 0.0 : done / total;
    final rejected = c.failedCount - c.skippedCount - c.unknownCount;
    final failed = rejected < 0 ? 0 : rejected;
    final finished = _isFinal(c.status);
    final waiting = c.liveNotice != null && !finished;
    final pacing = ref.watch(sendPacingProvider).valueOrNull;

    final statusText = switch (c.status) {
      CampaignStatus.completed => 'All messages sent.',
      CampaignStatus.withIssues =>
        'Finished. Some numbers did not get the message.',
      CampaignStatus.failed => c.lastError ?? 'Could not send.',
      CampaignStatus.cancelled => 'Stopped. Remaining numbers were not sent.',
      _ =>
        c.liveNotice ??
            (c.pendingContactIds == null
                ? 'Starting…'
                : 'Sending in the background. You can close the app.'),
    };

    return Scaffold(
      appBar: AppBar(title: Text(c.name)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              SizedBox(
                width: 140,
                height: 140,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 12,
                      strokeCap: StrokeCap.round,
                      backgroundColor: theme.colorScheme.primary.withValues(
                        alpha: 0.12,
                      ),
                    ),
                    Center(
                      child: Text(
                        '${(progress * 100).round()}%',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Stat(
                      Icons.check_circle_outline,
                      theme.colorScheme.primary,
                      'Sent',
                      c.sentCount,
                    ),
                    _Stat(
                      Icons.block_rounded,
                      theme.colorScheme.onSurfaceVariant,
                      'Skipped',
                      c.skippedCount,
                    ),
                    _Stat(
                      Icons.error_outline_rounded,
                      theme.colorScheme.error,
                      'Failed',
                      failed,
                    ),
                    _Stat(
                      Icons.help_outline_rounded,
                      AppColors.warningFg,
                      'Unconfirmed',
                      c.unknownCount,
                    ),
                    _Stat(
                      Icons.hourglass_bottom_rounded,
                      theme.colorScheme.onSurface,
                      'Remaining',
                      pending,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: waiting
                  ? AppColors.warningBg
                  : theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                  waiting
                      ? Icons.wifi_off_rounded
                      : (finished
                            ? Icons.flag_outlined
                            : Icons.cloud_upload_outlined),
                  size: 20,
                  color: waiting
                      ? AppColors.warningFg
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    statusText,
                    style: waiting
                        ? const TextStyle(color: AppColors.warningFg)
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (pacing != null && !finished) ...[
            const SizedBox(height: 10),
            Text(
              'Speed: ${pacing.label} · ${pacing.description}. '
              'Change it in Settings.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (c.skippedCount > 0 || c.unknownCount > 0 || failed > 0) ...[
            const SizedBox(height: 16),
            Text(
              'Skipped = marked "Don\'t message". Unconfirmed = the server did '
              'not answer in time; check WhatsApp before sending again. '
              'Details for each number are in History.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: finished
            ? FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: _stop,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop sending'),
              ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.color, this.label, this.value);

  final IconData icon;
  final Color color;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Text('$label: '),
          Text('$value', style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
