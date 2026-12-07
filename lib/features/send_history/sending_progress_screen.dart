import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../compose/compose_models.dart';
import '../settings/settings_models.dart';
import 'send_engine.dart';

class SendingProgressScreen extends ConsumerStatefulWidget {
  const SendingProgressScreen({
    super.key,
    required this.settings,
    required this.apiKey,
    required this.recipients,
    required this.isTemplate,
    required this.templateName,
    required this.templateLanguage,
    required this.templateBodyPreview,
    required this.templateParameters,
    required this.freeformText,
    this.media,
    this.pauseBetweenSends,
  });

  final AppSettingsState settings;
  final String apiKey;
  final List<SendRecipientInput> recipients;
  final bool isTemplate;
  final String templateName;
  final String templateLanguage;
  final String templateBodyPreview;
  final List<String> templateParameters;
  final String freeformText;
  final ComposeMedia? media;
  final Duration Function()? pauseBetweenSends;

  @override
  ConsumerState<SendingProgressScreen> createState() =>
      _SendingProgressScreenState();
}

class _SendingProgressScreenState extends ConsumerState<SendingProgressScreen>
    with WidgetsBindingObserver {
  late final ForegroundSendEngine _engine;
  SendProgressSnapshot? _snapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _engine = ForegroundSendEngine(
      sendRepo: ref.read(sendRepositoryProvider),
      contactsRepo: ref.read(contactsRepositoryProvider),
      evolutionClient: ref.read(evolutionApiClientProvider),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inForeground = state == AppLifecycleState.resumed;
    _engine.setForeground(inForeground);
  }

  Future<void> _start() async {
    await _engine.executeBatch(
      settings: widget.settings,
      apiKey: widget.apiKey,
      recipients: widget.recipients,
      isTemplate: widget.isTemplate,
      templateName: widget.templateName,
      templateLanguage: widget.templateLanguage,
      templateBodyPreview: widget.templateBodyPreview,
      templateParameters: widget.templateParameters,
      freeformText: widget.freeformText,
      media: widget.media,
      pauseBetweenSends: widget.pauseBetweenSends,
      onProgress: (snap) {
        if (mounted) {
          setState(() => _snapshot = snap);
        }
      },
    );
    ref.invalidate(sendBatchesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final pct = ((snap?.progress ?? 0) * 100).round();
    final isRunning = snap?.isRunning ?? true;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sending Progress'),
        automaticallyImplyLeading: !isRunning,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 120,
                    height: 120,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: snap?.progress ?? 0,
                          strokeWidth: 10,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                        Center(
                          child: Text(
                            '$pct%',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 28),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _StatLine(
                        icon: Icons.check_circle_outline,
                        color: AppColors.successFg,
                        label: 'Accepted',
                        value: '${snap?.accepted ?? 0}',
                      ),
                      const SizedBox(height: 8),
                      _StatLine(
                        icon: Icons.error_outline,
                        color: AppColors.errorFg,
                        label: 'Rejected',
                        value: '${snap?.rejected ?? 0}',
                      ),
                      const SizedBox(height: 8),
                      _StatLine(
                        icon: Icons.help_outline,
                        color: AppColors.warningFg,
                        label: 'Unknown / Skipped',
                        value: '${(snap?.unknown ?? 0) + (snap?.skipped ?? 0)}',
                      ),
                      const SizedBox(height: 8),
                      _StatLine(
                        icon: Icons.hourglass_bottom_rounded,
                        color: theme.colorScheme.onSurfaceVariant,
                        label: 'Remaining',
                        value: '${snap?.remaining ?? widget.recipients.length}',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  snap?.stopReason ??
                      (isRunning
                          ? 'Sending messages sequentially in the foreground. Keep this screen open until finished.'
                          : 'Batch finished.'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const Spacer(),
              if (isRunning)
                OutlinedButton.icon(
                  onPressed: () {
                    _engine.requestStop();
                  },
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: AppColors.errorFg,
                  ),
                  label: const Text(
                    'Stop Sending',
                    style: TextStyle(color: AppColors.errorFg),
                  ),
                )
              else
                FilledButton(
                  onPressed: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  child: const Text('Done'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text('$label: ', style: const TextStyle(fontSize: 13)),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ],
    );
  }
}
