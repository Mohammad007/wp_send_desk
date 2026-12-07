import 'dart:io';

import 'poster_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import 'compose_models.dart';
import 'recipient_picker_screen.dart';

class ComposeScreen extends ConsumerStatefulWidget {
  const ComposeScreen({super.key, this.initialDraft, this.initialGroupId});

  final MessageDraft? initialDraft;

  /// Pre-selects this group's members on the recipient screen.
  final String? initialGroupId;

  @override
  ConsumerState<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends ConsumerState<ComposeScreen> {
  static const Uuid _uuid = Uuid();

  ComposeKind _kind = ComposeKind.text;
  ComposeMedia? _media;
  String _mediaPath = '';
  bool get _isTemplate => _kind == ComposeKind.template;
  List<EvolutionTemplate> _templates = [];
  bool _loadingTemplates = false;
  String? _templateLoadError;
  EvolutionTemplate? _selectedTemplate;

  final _templateNameController = TextEditingController();
  final _templateLangController = TextEditingController(text: 'en_US');
  final _freeformController = TextEditingController();
  final List<TextEditingController> _paramControllers = [];

  String _draftId = '';

  @override
  void initState() {
    super.initState();
    final d = widget.initialDraft;
    _draftId = d?.id ?? _uuid.v4();
    if (d != null) {
      _kind = d.kind;
      _templateNameController.text = d.templateName;
      _templateLangController.text = d.templateLanguage;
      _freeformController.text = d.freeformText;
      for (final p in d.parameterValues) {
        _paramControllers.add(TextEditingController(text: p));
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadTemplates();
      if (d != null && d.kind.hasImage && d.mediaPath.isNotEmpty) {
        _restoreDraftImage(d.mediaPath);
      }
    });
  }

  Future<void> _restoreDraftImage(String path) async {
    final file = File(path);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final name = path.split(RegExp(r'[\\/]')).last;
    if (!mounted) return;
    setState(() {
      _mediaPath = path;
      _media = ComposeMedia(
        kind: _kind,
        bytes: bytes,
        fileName: name,
        mimeType: ComposeMedia.mimeTypeFor(name) ?? 'image/jpeg',
      );
    });
  }

  Future<void> _pickImage() async {
    final result = await pickPosterImage();
    if (result == null || !mounted) return;
    if (result.media == null) return _snack(result.error!);
    setState(() {
      _mediaPath = result.sourcePath;
      _media = result.media;
    });
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    _templateNameController.dispose();
    _templateLangController.dispose();
    _freeformController.dispose();
    for (final c in _paramControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null || !settings.isConfigured) return;

    final apiKey = await ref.read(secretStorageProvider).readToken();
    if (apiKey == null || apiKey.isEmpty) return;

    setState(() {
      _loadingTemplates = true;
      _templateLoadError = null;
    });

    try {
      final list = await ref
          .read(evolutionApiClientProvider)
          .fetchTemplates(
            baseUrl: settings.apiBaseUrl,
            instanceName: settings.instanceName,
            apiKey: apiKey,
          );
      if (!mounted) return;
      setState(() {
        _templates = list;
        if (list.isNotEmpty && _templateNameController.text.isEmpty) {
          _applyTemplate(list.first);
        }
      });
    } on EvolutionApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _templateLoadError =
            'Templates unavailable (${e.message}). You can use Text Message or enter a template manually.';
      });
    } finally {
      if (mounted) setState(() => _loadingTemplates = false);
    }
  }

  void _applyTemplate(EvolutionTemplate template) {
    _selectedTemplate = template;
    _templateNameController.text = template.name;
    _templateLangController.text = template.language;
    _syncParameterCount(template.bodyParameterCount);
  }

  void _syncParameterCount(int count) {
    while (_paramControllers.length < count) {
      _paramControllers.add(
        TextEditingController(text: _paramControllers.isEmpty ? '{name}' : ''),
      );
    }
    while (_paramControllers.length > count) {
      _paramControllers.removeLast().dispose();
    }
    setState(() {});
  }

  Future<void> _saveDraft() async {
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null) return;

    final draft = MessageDraft(
      id: _draftId,
      senderScope: settings.senderScope,
      mode: 'evolution',
      isTemplate: _isTemplate,
      kind: _kind,
      mediaPath: _kind.hasImage ? _mediaPath : '',
      templateName: _templateNameController.text.trim(),
      templateLanguage: _templateLangController.text.trim(),
      templateBodyPreview: _selectedTemplate?.bodyText ?? '',
      freeformText: _freeformController.text,
      parameterValues: _paramControllers.map((c) => c.text).toList(),
      updatedAt: DateTime.now(),
    );

    await ref.read(composeRepositoryProvider).saveDraft(draft);
    ref.invalidate(draftsProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Draft saved locally. No messages were sent.'),
      ),
    );
  }

  void _goToRecipients() {
    if (_isTemplate) {
      if (_templateNameController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter or select a template name.')),
        );
        return;
      }
      if (_templateLangController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Template language code is required.')),
        );
        return;
      }
    } else if (_kind.hasImage) {
      if (_media == null) {
        _snack('Pick a poster image first.');
        return;
      }
    } else {
      if (_freeformController.text.trim().isEmpty) {
        _snack('Message body cannot be empty.');
        return;
      }
    }
    final media = _kind.hasImage && _media != null
        ? ComposeMedia(
            kind: _kind,
            bytes: _media!.bytes,
            fileName: _media!.fileName,
            mimeType: _media!.mimeType,
          )
        : null;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecipientPickerScreen(
          isTemplate: _isTemplate,
          templateName: _templateNameController.text.trim(),
          templateLanguage: _templateLangController.text.trim(),
          templateBodyPreview: _selectedTemplate?.bodyText ?? '',
          templateParameters: _paramControllers.map((c) => c.text).toList(),
          freeformText: _freeformController.text,
          media: media,
          initialGroupId: widget.initialGroupId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider).valueOrNull;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Compose Message'),
        actions: [
          TextButton.icon(
            onPressed: _saveDraft,
            icon: const Icon(Icons.bookmark_border_rounded, size: 18),
            label: const Text('Save Draft'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (settings == null || !settings.isConfigured)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Evolution API is not verified yet. Configure API Base URL, Instance Name, and API Key in Settings before sending.',
                  style: TextStyle(color: AppColors.warningFg, fontSize: 12),
                ),
              ),
            Text(
              'Message type',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in ComposeKind.values)
                  ChoiceChip(
                    avatar: Icon(switch (k) {
                      ComposeKind.text => Icons.edit_note_rounded,
                      ComposeKind.poster => Icons.portrait_outlined,
                      ComposeKind.template => Icons.article_outlined,
                    }, size: 18),
                    label: Text(k.label),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (_isTemplate) ...[
              if (_loadingTemplates)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: LinearProgressIndicator(),
                ),
              if (_templateLoadError != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _templateLoadError!,
                    style: const TextStyle(
                      color: AppColors.warningFg,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_templates.isNotEmpty) ...[
                DropdownButtonFormField<EvolutionTemplate>(
                  initialValue: _selectedTemplate,
                  decoration: const InputDecoration(
                    labelText: 'Instance Templates',
                  ),
                  items: _templates
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text('${t.name} (${t.language})'),
                        ),
                      )
                      .toList(),
                  onChanged: (t) {
                    if (t != null) _applyTemplate(t);
                  },
                ),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _templateNameController,
                      decoration: const InputDecoration(
                        labelText: 'Template name *',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _templateLangController,
                      decoration: const InputDecoration(
                        labelText: 'Locale *',
                        hintText: 'en_US',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Template Body Parameters',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove parameter',
                    onPressed: _paramControllers.isEmpty
                        ? null
                        : () =>
                              _syncParameterCount(_paramControllers.length - 1),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  IconButton(
                    tooltip: 'Add parameter',
                    onPressed: () =>
                        _syncParameterCount(_paramControllers.length + 1),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const Text(
                'Supports {name} and {phone} placeholders.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _paramControllers.length; i++) ...[
                TextField(
                  controller: _paramControllers[i],
                  decoration: InputDecoration(
                    labelText: 'Parameter {{${i + 1}}} *',
                    hintText: i == 0 ? '{name}' : 'Enter value',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
              ],
            ] else ...[
              if (_kind.hasImage) ...[
                _ImagePickerCard(
                  kind: _kind,
                  media: _media,
                  onPick: _pickImage,
                  onRemove: () => setState(() {
                    _media = null;
                    _mediaPath = '';
                  }),
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _freeformController,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: _kind.hasImage
                      ? 'Caption text (optional)'
                      : 'WhatsApp Text Message *',
                  hintText: 'Hi {name}, ...',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              const Text(
                'Allowed placeholders: {name}, {phone}. Any unresolved {variable} blocks sending.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _goToRecipients,
              child: const Text('Next: Select Recipients →'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePickerCard extends StatelessWidget {
  const _ImagePickerCard({
    required this.kind,
    required this.media,
    required this.onPick,
    required this.onRemove,
  });

  final ComposeKind kind;
  final ComposeMedia? media;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const name = 'Poster';
    const hint = 'Image, best 1080 × 1350 (4:5) · JPG, PNG or WEBP';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: kind == ComposeKind.poster ? 360 : 240,
              ),
              child: AspectRatio(
                aspectRatio: kind.previewAspectRatio,
                child: media == null
                    ? InkWell(
                        onTap: onPick,
                        child: Container(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 40,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 8),
                              Text('Tap to choose $name image *'),
                              const SizedBox(height: 4),
                              Text(hint, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                      )
                    : Image.memory(media!.bytes, fit: BoxFit.cover),
              ),
            ),
          ),
          if (media != null)
            ListTile(
              dense: true,
              leading: const Icon(Icons.image_outlined),
              title: Text(
                media!.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text('${media!.sizeLabel} · JPG/PNG/WEBP, max 5 MB'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Change image',
                    onPressed: onPick,
                    icon: const Icon(Icons.swap_horiz_rounded),
                  ),
                  IconButton(
                    tooltip: 'Remove image',
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
