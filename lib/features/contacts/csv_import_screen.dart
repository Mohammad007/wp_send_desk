import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/status_pill.dart';
import 'contact_models.dart';

class CsvImportScreen extends ConsumerStatefulWidget {
  const CsvImportScreen({super.key});

  @override
  ConsumerState<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends ConsumerState<CsvImportScreen> {
  String? _fileName;
  String? _csvContent;
  CsvImportPreviewResult? _preview;
  bool _isSaving = false;

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    String content;
    if (file.bytes != null) {
      content = utf8.decode(file.bytes!, allowMalformed: true);
    } else if (file.path != null) {
      content = await File(file.path!).readAsString();
    } else {
      return;
    }

    setState(() {
      _fileName = file.name;
      _csvContent = content;
    });
    await _runPreview();
  }

  Future<void> _runPreview() async {
    if (_csvContent == null) return;
    final preview = await ref
        .read(contactsControllerProvider.notifier)
        .previewCsv(csvContent: _csvContent!);
    if (mounted) {
      setState(() => _preview = preview);
    }
  }

  Future<void> _saveValid() async {
    final preview = _preview;
    if (preview == null || preview.validRows.isEmpty) return;
    setState(() => _isSaving = true);
    try {
      final count = await ref
          .read(contactsControllerProvider.notifier)
          .commitCsvImport(preview.validRows);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Imported $count contacts.')));
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import Contacts (CSV)')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.folder_open_rounded),
                    label: Text(
                      _fileName == null
                          ? 'Choose CSV file'
                          : 'Change ($_fileName)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'CSV format (2 columns):\n'
                      'name,mobile\n'
                      'Rahul Sharma,9876543210\n'
                      'Priya Verma,+91 91234 56789\n'
                      ',9812345678   → saved as Test-01',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (preview != null) ...[
              if (preview.headerError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        preview.headerError!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusPill(
                        label: 'Valid: ${preview.validRows.length}',
                        tone: PillTone.success,
                        icon: Icons.check_rounded,
                      ),
                      StatusPill(
                        label: 'Duplicate: ${preview.duplicateRows.length}',
                        tone: PillTone.neutral,
                        icon: Icons.content_copy_rounded,
                      ),
                      StatusPill(
                        label: 'Invalid: ${preview.invalidRows.length}',
                        tone: PillTone.warning,
                        icon: Icons.warning_amber_rounded,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: preview.rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final r = preview.rows[index];
                      final pill = switch (r.status) {
                        CsvRowValidationStatus.valid => const StatusPill(
                          label: 'Valid',
                          tone: PillTone.success,
                        ),
                        CsvRowValidationStatus.duplicate => const StatusPill(
                          label: 'Duplicate',
                          tone: PillTone.neutral,
                        ),
                        CsvRowValidationStatus.invalid => const StatusPill(
                          label: 'Invalid',
                          tone: PillTone.warning,
                        ),
                      };
                      return Card(
                        child: ListTile(
                          title: Text(r.rawName),
                          subtitle: Text(
                            '${r.normalizedPhone ?? r.rawPhone}'
                            '${r.errorMessage != null ? " · ${r.errorMessage}" : ""}',
                          ),
                          trailing: pill,
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: (preview.validRows.isEmpty || _isSaving)
                          ? null
                          : _saveValid,
                      child: Text(
                        'Save contacts (${preview.validRows.length})',
                      ),
                    ),
                  ),
                ),
              ],
            ] else
              const Expanded(
                child: Center(
                  child: Text('Select a .csv file to preview rows.'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
