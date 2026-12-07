import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_pill.dart';
import 'chat_models.dart';
import 'chat_parser.dart';

class ChatImportPreviewScreen extends ConsumerStatefulWidget {
  const ChatImportPreviewScreen({super.key, required this.files});

  final List<({String name, String content})> files;

  @override
  ConsumerState<ChatImportPreviewScreen> createState() =>
      _ChatImportPreviewScreenState();
}

class _ChatImportPreviewScreenState
    extends ConsumerState<ChatImportPreviewScreen> {
  DateOrderPreference _dateOrder = DateOrderPreference.dayFirst;
  late List<ParsedChatImport> _parsedFiles;
  String _operatorSenderName = '';
  String? _linkedContactId;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _reparse();
  }

  void _reparse() {
    _parsedFiles = widget.files
        .map(
          (f) => WhatsAppChatParser.parse(
            fileName: f.name,
            content: f.content,
            dateOrder: _dateOrder,
          ),
        )
        .toList();
    if (_operatorSenderName.isEmpty &&
        _parsedFiles.isNotEmpty &&
        _parsedFiles.first.detectedSenders.isNotEmpty) {
      _operatorSenderName = _parsedFiles.first.detectedSenders.first;
    }
  }

  Future<void> _commitImport() async {
    setState(() => _isSaving = true);
    var totalInserted = 0;
    var totalDupes = 0;
    try {
      for (final parsed in _parsedFiles) {
        final res = await ref
            .read(chatsControllerProvider.notifier)
            .importChat(
              parsed: parsed,
              title: parsed.suggestedTitle,
              operatorSenderName: _operatorSenderName,
              linkedContactId: _linkedContactId,
            );
        totalInserted += res.insertedCount;
        totalDupes += res.skippedDuplicates;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported $totalInserted messages ($totalDupes duplicates skipped).',
          ),
        ),
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsControllerProvider).valueOrNull ?? [];
    final anyAmbiguous = _parsedFiles.any((f) => f.isDateAmbiguous);
    final allSenders = <String>{
      for (final f in _parsedFiles) ...f.detectedSenders,
    }.toList()..sort();
    final totalValid = _parsedFiles.fold<int>(
      0,
      (sum, f) => sum + f.validMessageCount,
    );
    final totalUnsupported = _parsedFiles.fold<int>(
      0,
      (sum, f) => sum + f.unsupportedCount,
    );
    final firstFile = _parsedFiles.first;
    final timeFmt = DateFormat('yyyy-MM-dd HH:mm');

    return Scaffold(
      appBar: AppBar(title: const Text('Chat Import Preview')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _parsedFiles.length == 1
                          ? firstFile.fileName
                          : '${_parsedFiles.length} chat files selected',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        StatusPill(
                          label: '$totalValid messages',
                          tone: PillTone.success,
                        ),
                        if (totalUnsupported > 0)
                          StatusPill(
                            label: '$totalUnsupported unsupported/system lines',
                            tone: PillTone.warning,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (anyAmbiguous) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Date format is ambiguous (all day/month numbers are ≤ 12). '
                  'Choose how dates should be parsed:',
                  style: TextStyle(
                    color: AppColors.warningFg,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            DropdownButtonFormField<DateOrderPreference>(
              initialValue: _dateOrder,
              decoration: const InputDecoration(labelText: 'Date format'),
              items: DateOrderPreference.values
                  .map((d) => DropdownMenuItem(value: d, child: Text(d.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _dateOrder = v;
                    _reparse();
                  });
                }
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: allSenders.contains(_operatorSenderName)
                  ? _operatorSenderName
                  : null,
              decoration: const InputDecoration(
                labelText: 'Your sender name (Operator)',
              ),
              items: allSenders
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _operatorSenderName = v);
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              initialValue: _linkedContactId,
              decoration: const InputDecoration(
                labelText: 'Link to existing contact (Optional)',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Not linked'),
                ),
                ...contacts.map(
                  (c) => DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text('${c.name} (${c.phoneE164})'),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _linkedContactId = v),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'On-device only: imported chats are never uploaded, do not grant opt-in consent, and do not verify WhatsApp service windows.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Preview (first 5 lines)',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: firstFile.messages.take(5).map((m) {
                    if (m.isUnsupportedLine) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '[Unsupported] ${m.rawLine}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.warningFg,
                          ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${timeFmt.format(m.timestamp)} · ${m.senderName}: ${m.content}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _isSaving ? null : _commitImport,
              child: Text('Import chat ($totalValid messages)'),
            ),
          ],
        ),
      ),
    );
  }
}
