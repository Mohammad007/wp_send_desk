import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_pill.dart';
import '../contacts/contact_models.dart';
import '../send_history/send_engine.dart';
import '../send_history/sending_progress_screen.dart';
import '../campaigns/campaign_launcher.dart';
import '../campaigns/campaign_models.dart';
import '../campaigns/campaign_progress_screen.dart';
import 'compose_models.dart';

class ReviewConfirmScreen extends ConsumerStatefulWidget {
  const ReviewConfirmScreen({
    super.key,
    required this.selectedContacts,
    required this.excludedContacts,
    required this.isTemplate,
    required this.templateName,
    required this.templateLanguage,
    required this.templateBodyPreview,
    required this.templateParameters,
    required this.freeformText,
    this.media,
  });

  final List<Contact> selectedContacts;
  final List<Contact> excludedContacts;
  final bool isTemplate;
  final String templateName;
  final String templateLanguage;
  final String templateBodyPreview;
  final List<String> templateParameters;
  final String freeformText;
  final ComposeMedia? media;

  @override
  ConsumerState<ReviewConfirmScreen> createState() =>
      _ReviewConfirmScreenState();
}

class _ReviewConfirmScreenState extends ConsumerState<ReviewConfirmScreen> {
  bool _submitting = false;
  int _previewIndex = 0;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider).valueOrNull;
    final theme = Theme.of(context);

    final recipients = <SendRecipientInput>[
      for (final c in widget.selectedContacts)
        SendRecipientInput(
          contactId: c.id,
          name: c.name,
          phoneE164: c.phoneE164,
        ),
    ];

    final unresolvedErrors = <String>[];
    if (recipients.isNotEmpty) {
      final sample = recipients[_previewIndex.clamp(0, recipients.length - 1)];
      if (widget.isTemplate) {
        unresolvedErrors.addAll(
          PersonalizationEngine.findUnresolvedInParameters(
            widget.templateParameters,
            recipientName: sample.name,
            recipientPhone: sample.phoneE164,
          ),
        );
      } else {
        final res = PersonalizationEngine.resolveText(
          widget.freeformText,
          recipientName: sample.name,
          recipientPhone: sample.phoneE164,
        );
        unresolvedErrors.addAll(res.unresolvedTokens);
      }
    }

    final previewText = recipients.isEmpty
        ? ''
        : (widget.isTemplate
              ? PersonalizationEngine.renderTemplatePreview(
                  templateBody: widget.templateBodyPreview,
                  resolvedParameters:
                      PersonalizationEngine.resolveTemplateParameters(
                        widget.templateParameters,
                        recipientName: recipients[_previewIndex].name,
                        recipientPhone: recipients[_previewIndex].phoneE164,
                      ),
                )
              : PersonalizationEngine.resolveText(
                  widget.freeformText,
                  recipientName: recipients[_previewIndex].name,
                  recipientPhone: recipients[_previewIndex].phoneE164,
                ).resolvedText);

    final isConfigured = settings?.isConfigured ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Review & Confirm')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _SummaryRow(
                      label: 'Instance',
                      value: settings?.senderLabel ?? 'Not configured',
                    ),
                    const Divider(height: 20),
                    _SummaryRow(
                      label: 'Total Recipients',
                      value: '${recipients.length}',
                    ),
                    const Divider(height: 20),
                    _SummaryRow(
                      label: 'Excluded Contacts',
                      value: '${widget.excludedContacts.length}',
                    ),
                    const Divider(height: 20),
                    _SummaryRow(
                      label: widget.isTemplate ? 'Template' : 'Message Type',
                      value: widget.isTemplate
                          ? '${widget.templateName} (${widget.templateLanguage})'
                          : (widget.media == null
                                ? 'Text Message'
                                : '${widget.media!.kind.label} (${widget.media!.sizeLabel})'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (recipients.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Personalized Preview',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (recipients.length > 1)
                    DropdownButton<int>(
                      value: _previewIndex,
                      items: [
                        for (var i = 0; i < recipients.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(recipients[i].name),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _previewIndex = v);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.media != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 320),
                        child: AspectRatio(
                          aspectRatio: widget.media!.kind.previewAspectRatio,
                          child: Image.memory(
                            widget.media!.bytes,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    if (previewText.trim().isNotEmpty || widget.media == null)
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(previewText),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (!isConfigured) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.errorBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Evolution API is not configured. Go to Settings to enter your API Base URL, Instance Name, and API Key.',
                  style: TextStyle(
                    color: AppColors.errorFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (unresolvedErrors.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.errorBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Sending blocked — unresolved or empty variables: ${unresolvedErrors.join(", ")}',
                  style: const TextStyle(
                    color: AppColors.errorFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              'Actual Recipients (${recipients.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < recipients.take(10).length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      dense: true,
                      title: Text(recipients[i].name),
                      subtitle: Text(recipients[i].phoneE164),
                      trailing: const StatusPill(
                        label: 'Opted-in',
                        tone: PillTone.success,
                      ),
                    ),
                  ],
                  if (recipients.length > 10)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '+ ${recipients.length - 10} more recipients',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
            if (widget.excludedContacts.isNotEmpty) ...[
              const SizedBox(height: 16),
              ExpansionTile(
                title: Text(
                  'Excluded Contacts (${widget.excludedContacts.length})',
                ),
                children: [
                  for (final c in widget.excludedContacts)
                    ListTile(
                      dense: true,
                      title: Text(c.name),
                      subtitle: Text(c.phoneE164),
                      trailing: StatusPill(
                        label: c.exclusionReason,
                        tone: PillTone.warning,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warningBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.isTemplate
                    ? 'This sends the template one by one to ${recipients.length} recipient(s). Keep the app open while sending.'
                    : 'Sends one by one to ${recipients.length} recipient(s) in the background, at the speed set in Settings. You can close the app.',
                style: const TextStyle(
                  color: AppColors.warningFg,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed:
                  (_submitting ||
                      !isConfigured ||
                      recipients.isEmpty ||
                      unresolvedErrors.isNotEmpty)
                  ? null
                  : () => _startSending(recipients),
              icon: const Icon(Icons.send_rounded),
              label: Text(
                _submitting
                    ? 'Starting...'
                    : 'Confirm & Send (${recipients.length})',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startSending(List<SendRecipientInput> recipients) async {
    if (_submitting) return;
    setState(() => _submitting = true);

    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null) return;

    // Text and poster go through the background campaign sender: it keeps
    // sending when the app is closed and waits out network drops.
    if (!widget.isTemplate) {
      try {
        final campaign = await CampaignLauncher.launch(
          ref: ref,
          settings: settings,
          name: 'Compose · ${recipients.length} recipients',
          kind: widget.media?.kind ?? ComposeKind.text,
          text: widget.freeformText,
          media: widget.media,
          target: CampaignTarget.multiple,
          contactIds: [for (final r in recipients) r.contactId],
        );
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CampaignProgressScreen(campaignId: campaign.id),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        setState(() => _submitting = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not start sending: $e')));
      }
      return;
    }

    final apiKey = await ref.read(secretStorageProvider).readToken() ?? '';
    final pacing = await ref.read(sendPacingProvider.future);
    if (!mounted) return;

    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SendingProgressScreen(
          settings: settings,
          apiKey: apiKey,
          recipients: recipients,
          isTemplate: widget.isTemplate,
          templateName: widget.templateName,
          templateLanguage: widget.templateLanguage,
          templateBodyPreview: widget.templateBodyPreview,
          templateParameters: widget.templateParameters,
          freeformText: widget.freeformText,
          media: widget.media,
          pauseBetweenSends: pacing.schedule(),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
