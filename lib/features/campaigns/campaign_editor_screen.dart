import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/phone_normalizer.dart';
import '../compose/compose_models.dart';
import '../compose/poster_picker.dart';
import '../../core/widgets/premium.dart';
import '../../core/widgets/status_pill.dart';
import '../chats/chat_widgets.dart';
import '../contacts/contact_models.dart';
import '../groups/groups_repository.dart';
import 'campaign_launcher.dart';
import 'campaign_models.dart';
import 'campaign_progress_screen.dart';

/// Create a campaign: message (text / poster), recipients
/// (one number, many numbers or a group) and when to send.
class CampaignEditorScreen extends ConsumerStatefulWidget {
  const CampaignEditorScreen({super.key, this.initialGroupId});

  final String? initialGroupId;

  @override
  ConsumerState<CampaignEditorScreen> createState() =>
      _CampaignEditorScreenState();
}

class _CampaignEditorScreenState extends ConsumerState<CampaignEditorScreen> {
  final _nameCtrl = TextEditingController();
  final _textCtrl = TextEditingController();
  final _singleNameCtrl = TextEditingController();
  final _singlePhoneCtrl = TextEditingController();
  final _numbersCtrl = TextEditingController();

  ComposeKind _kind = ComposeKind.text;
  ComposeMedia? _media;
  CampaignTarget _target = CampaignTarget.multiple;
  String? _groupId;
  final Set<String> _pickedContactIds = {};
  bool _sendNow = true;
  DateTime _scheduledAt = DateTime.now().add(const Duration(hours: 1));
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_textCtrl, _numbersCtrl, _singlePhoneCtrl]) {
      c.addListener(_onInputChanged);
    }
    if (widget.initialGroupId != null) {
      _target = CampaignTarget.group;
      _groupId = widget.initialGroupId;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _textCtrl.dispose();
    _singleNameCtrl.dispose();
    _singlePhoneCtrl.dispose();
    _numbersCtrl.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _pickImage() async {
    final result = await pickPosterImage();
    if (result == null || !mounted) return;
    if (result.media == null) return _snack(result.error!);
    setState(() => _media = result.media);
  }

  Future<void> _pickContacts() async {
    final contacts = await ref.read(contactsRepositoryProvider).getAll();
    if (!mounted) return;
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _ContactPickSheet(contacts: contacts, initial: _pickedContactIds),
    );
    if (result != null) {
      setState(() {
        _pickedContactIds
          ..clear()
          ..addAll(result);
      });
    }
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (time == null) return;
    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// Splits pasted text into numbers; lines like "Rahul, 98765 43210" keep
  /// the name.
  List<({String name, String raw})> _parseNumbers(String text) {
    final out = <({String name, String raw})>[];
    for (final line in text.split(RegExp(r'[\n;]'))) {
      final l = line.trim();
      if (l.isEmpty) continue;
      final parts = l.split(',').map((e) => e.trim()).toList();
      if (parts.length == 2 && RegExp(r'[A-Za-z]').hasMatch(parts[0])) {
        out.add((name: parts[0], raw: parts[1]));
      } else {
        for (final part in parts) {
          if (part.isNotEmpty) out.add((name: '', raw: part));
        }
      }
    }
    return out;
  }

  Future<void> _save() async {
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null || !settings.isConfigured) {
      return _snack('Connect and verify Evolution API in Settings first.');
    }
    if (_kind.hasImage && _media == null) {
      return _snack('Pick the poster image.');
    }
    if (!_kind.hasImage && _textCtrl.text.trim().isEmpty) {
      return _snack('Write the message text.');
    }
    final unresolved = PersonalizationEngine.resolveText(
      _textCtrl.text,
      recipientName: 'x',
      recipientPhone: 'x',
    ).unresolvedTokens;
    if (unresolved.isNotEmpty) {
      return _snack(
        'Unknown placeholder: ${unresolved.join(', ')}. Use {name} or {phone}.',
      );
    }
    if (!_sendNow && _scheduledAt.isBefore(DateTime.now())) {
      return _snack('Pick a time in the future, or choose "Send now".');
    }

    setState(() => _saving = true);
    try {
      final contactsRepo = ref.read(contactsRepositoryProvider);
      final contactIds = <String>[];
      final invalid = <String>[];

      if (_target == CampaignTarget.single) {
        final n = PhoneNormalizer.normalizeIndia(_singlePhoneCtrl.text);
        if (!n.isValid) {
          return _snack(n.error ?? 'Invalid mobile number');
        }
        final c = await contactsRepo.findOrCreateByPhone(
          e164: n.e164!,
          name: _singleNameCtrl.text,
          source: 'Campaign',
        );
        contactIds.add(c.id);
      } else if (_target == CampaignTarget.multiple) {
        contactIds.addAll(_pickedContactIds);
        for (final entry in _parseNumbers(_numbersCtrl.text)) {
          final n = PhoneNormalizer.normalizeIndia(entry.raw);
          if (!n.isValid) {
            invalid.add(entry.raw);
            continue;
          }
          final c = await contactsRepo.findOrCreateByPhone(
            e164: n.e164!,
            name: entry.name,
            source: 'Campaign',
          );
          if (!contactIds.contains(c.id)) contactIds.add(c.id);
        }
        if (invalid.isNotEmpty) {
          return _snack('Invalid numbers: ${invalid.take(5).join(', ')}');
        }
        if (contactIds.isEmpty) {
          return _snack('Add at least one number or pick contacts.');
        }
      } else {
        if (_groupId == null) return _snack('Choose a group.');
        final members = await ref
            .read(groupsRepositoryProvider)
            .getMembers(_groupId!);
        if (members.isEmpty) return _snack('This group has no members.');
      }

      final campaign = await CampaignLauncher.launch(
        ref: ref,
        settings: settings,
        name: _nameCtrl.text,
        kind: _kind,
        text: _textCtrl.text,
        media: _media,
        target: _target,
        groupId: _groupId,
        contactIds: contactIds,
        scheduledAt: _sendNow ? null : _scheduledAt,
      );
      await ref.read(contactsControllerProvider.notifier).refresh();
      if (!mounted) return;
      if (_sendNow) {
        // Show live progress; sending continues if the user leaves.
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CampaignProgressScreen(campaignId: campaign.id),
          ),
        );
        return;
      }
      _snack(
        'Campaign scheduled for ${DateFormat('d MMM, h:mm a').format(_scheduledAt)}.',
      );
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  int _validNumberCount() {
    var n = 0;
    for (final e in _parseNumbers(_numbersCtrl.text)) {
      if (PhoneNormalizer.normalizeIndia(e.raw).isValid) n++;
    }
    return n;
  }

  int _recipientEstimate(List<ContactGroup> groups) {
    switch (_target) {
      case CampaignTarget.single:
        return PhoneNormalizer.normalizeIndia(_singlePhoneCtrl.text).isValid
            ? 1
            : 0;
      case CampaignTarget.multiple:
        return _pickedContactIds.length + _validNumberCount();
      case CampaignTarget.group:
        for (final g in groups) {
          if (g.id == _groupId) return g.memberCount;
        }
        return 0;
    }
  }

  void _setPreset(DateTime at) => setState(() {
    _sendNow = false;
    _scheduledAt = at;
  });

  void _insertToken(String token) {
    final t = _textCtrl.text;
    final sel = _textCtrl.selection;
    final start = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    _textCtrl.value = TextEditingValue(
      text: t.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final List<ContactGroup> groups =
        ref.watch(groupsProvider).valueOrNull ?? const [];
    final recipients = _recipientEstimate(groups);
    final previewText = PersonalizationEngine.resolveText(
      _textCtrl.text.trim(),
      recipientName: 'Rahul',
      recipientPhone: '+919876543210',
    ).resolvedText;
    final now = DateTime.now();
    final tonight = DateTime(now.year, now.month, now.day, 19);
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 10);

    return Scaffold(
      appBar: AppBar(title: const Text('New Campaign')),
      bottomNavigationBar: _BottomBar(
        saving: _saving,
        sendNow: _sendNow,
        recipients: recipients,
        when: _scheduledAt,
        onPressed: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.sentences,
            style: theme.textTheme.titleMedium,
            decoration: const InputDecoration(
              hintText: 'Campaign name, e.g. Diwali offer',
              prefixIcon: Icon(Icons.campaign_rounded),
            ),
          ),
          const SizedBox(height: 16),

          // 1. Message
          _StepCard(
            step: 1,
            title: 'Message',
            subtitle: 'What do you want to send?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final k in const [
                      ComposeKind.text,
                      ComposeKind.poster,
                    ]) ...[
                      Expanded(
                        child: _OptionTile(
                          icon: switch (k) {
                            ComposeKind.poster => Icons.portrait_rounded,
                            _ => Icons.notes_rounded,
                          },
                          label: switch (k) {
                            ComposeKind.poster => 'Poster',
                            _ => 'Text',
                          },
                          caption: switch (k) {
                            ComposeKind.poster => 'Tall image',
                            _ => 'Message only',
                          },
                          selected: _kind == k,
                          onTap: () => setState(() => _kind = k),
                        ),
                      ),
                      if (k != ComposeKind.poster) const SizedBox(width: 10),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: _kind.hasImage
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _ImageDrop(
                            kind: _kind,
                            media: _media,
                            onPick: _pickImage,
                            onRemove: () => setState(() => _media = null),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                TextField(
                  controller: _textCtrl,
                  minLines: 4,
                  maxLines: 8,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: _kind.hasImage
                        ? 'Caption (optional)'
                        : 'Message text',
                    hintText: 'Namaste {name}, ...',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Insert:', style: theme.textTheme.bodySmall),
                    for (final token in const ['{name}', '{phone}'])
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 16),
                        label: Text(token),
                        onPressed: () => _insertToken(token),
                      ),
                  ],
                ),
                if (previewText.isNotEmpty ||
                    (_kind.hasImage && _media != null)) ...[
                  const SizedBox(height: 16),
                  _PreviewPhone(
                    media: _kind.hasImage ? _media : null,
                    kind: _kind,
                    text: previewText,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Recipients
          _StepCard(
            step: 2,
            title: 'Send to',
            subtitle: recipients == 0
                ? 'Choose who receives it'
                : '$recipients recipient${recipients == 1 ? '' : 's'} selected',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final t in CampaignTarget.values) ...[
                      Expanded(
                        child: _OptionTile(
                          icon: switch (t) {
                            CampaignTarget.single => Icons.person_rounded,
                            CampaignTarget.multiple => Icons.people_alt_rounded,
                            CampaignTarget.group => Icons.groups_rounded,
                          },
                          label: switch (t) {
                            CampaignTarget.single => 'One',
                            CampaignTarget.multiple => 'Many',
                            CampaignTarget.group => 'Group',
                          },
                          caption: switch (t) {
                            CampaignTarget.single => 'Single number',
                            CampaignTarget.multiple => 'Paste or pick',
                            CampaignTarget.group => 'Saved group',
                          },
                          selected: _target == t,
                          onTap: () => setState(() => _target = t),
                        ),
                      ),
                      if (t != CampaignTarget.values.last)
                        const SizedBox(width: 10),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                ..._buildTargetFields(groups),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. When
          _StepCard(
            step: 3,
            title: 'When',
            subtitle: _sendNow
                ? 'Starts as soon as you tap Start'
                : DateFormat('EEE, d MMM · h:mm a').format(_scheduledAt),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _OptionTile(
                        icon: Icons.bolt_rounded,
                        label: 'Send now',
                        caption: 'Start immediately',
                        selected: _sendNow,
                        onTap: () => setState(() => _sendNow = true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OptionTile(
                        icon: Icons.event_rounded,
                        label: 'Schedule',
                        caption: 'Pick date & time',
                        selected: !_sendNow,
                        onTap: () => setState(() => _sendNow = false),
                      ),
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: _sendNow
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _PresetChip(
                                    label: 'In 1 hour',
                                    onTap: () => _setPreset(
                                      DateTime.now().add(
                                        const Duration(hours: 1),
                                      ),
                                    ),
                                  ),
                                  if (tonight.isAfter(now))
                                    _PresetChip(
                                      label: 'Tonight 7 PM',
                                      onTap: () => _setPreset(tonight),
                                    ),
                                  _PresetChip(
                                    label: 'Tomorrow 10 AM',
                                    onTap: () => _setPreset(tomorrow),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              _DateTile(at: _scheduledAt, onTap: _pickDateTime),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warningBg.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.15 : 1,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: AppColors.warningFg,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sends one by one with a 3–7 second gap, in the background. '
                    'Contacts marked "Don\'t message" are skipped. Battery saver '
                    'can delay a scheduled start by a few minutes.',
                    style: TextStyle(
                      color: AppColors.warningFg,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildTargetFields(List<ContactGroup> groups) {
    switch (_target) {
      case CampaignTarget.single:
        return [
          TextField(
            controller: _singleNameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _singlePhoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              prefixText: '+91  ',
              hintText: '98765 43210',
              prefixIcon: Icon(Icons.phone_android_rounded),
            ),
          ),
        ];
      case CampaignTarget.multiple:
        final valid = _validNumberCount();
        final total = _parseNumbers(_numbersCtrl.text).length;
        return [
          TextField(
            controller: _numbersCtrl,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Paste mobile numbers',
              hintText: '9876543210\n9123456789\nRahul, 9812345678',
              alignLabelWithHint: true,
            ),
          ),
          if (total > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                StatusPill(
                  label: '$valid valid',
                  tone: PillTone.success,
                  icon: Icons.check_rounded,
                ),
                if (total > valid)
                  StatusPill(
                    label: '${total - valid} invalid',
                    tone: PillTone.warning,
                    icon: Icons.error_outline_rounded,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _pickContacts,
            icon: const Icon(Icons.contacts_rounded, size: 18),
            label: Text(
              _pickedContactIds.isEmpty
                  ? 'Pick from saved contacts'
                  : '${_pickedContactIds.length} contacts picked · change',
            ),
          ),
        ];
      case CampaignTarget.group:
        if (groups.isEmpty) {
          return const [
            _InlineHint(
              icon: Icons.groups_rounded,
              text: 'No groups yet. Create one from Contacts → Groups.',
            ),
          ];
        }
        return [
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _GroupRow(
                name: g.name,
                members: g.memberCount,
                selected: _groupId == g.id,
                onTap: () => setState(() => _groupId = g.id),
              ),
            ),
        ];
    }
  }
}

/// Numbered section card.
class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final int step;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    gradient: AppColors.heroGradient,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$step',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(subtitle, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

/// Selectable tile with icon, label and caption.
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.label,
    required this.caption,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String caption;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected
            ? primary.withValues(alpha: 0.1)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? primary : Colors.transparent,
          width: 1.6,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      icon,
                      size: 26,
                      color: selected
                          ? primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    if (selected)
                      Positioned(
                        right: -10,
                        top: -6,
                        child: Container(
                          decoration: BoxDecoration(
                            color: primary,
                            shape: BoxShape.circle,
                          ),
                          padding: const EdgeInsets.all(1.5),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: selected ? primary : theme.colorScheme.onSurface,
                  ),
                ),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageDrop extends StatelessWidget {
  const _ImageDrop({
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
    const label = 'poster';
    const size = '1080 × 1350';
    final m = media;

    if (m == null) {
      return InkWell(
        onTap: onPick,
        borderRadius: BorderRadius.circular(18),
        child: CustomPaint(
          painter: _DashedBorder(color: theme.colorScheme.primary),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                const IconBadge(
                  icon: Icons.add_photo_alternate_rounded,
                  size: 52,
                ),
                const SizedBox(height: 10),
                Text(
                  'Upload $label image',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Best size $size · JPG, PNG, WEBP · max 5 MB',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: kind == ComposeKind.poster ? 340 : 220,
              ),
              child: AspectRatio(
                aspectRatio: kind.previewAspectRatio,
                child: Image.memory(m.bytes, fit: BoxFit.cover),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 24, 8, 8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.65),
                  ],
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${m.fileName} · ${m.sizeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _GlassButton(
                    icon: Icons.swap_horiz_rounded,
                    tooltip: 'Change image',
                    onTap: onPick,
                  ),
                  const SizedBox(width: 6),
                  _GlassButton(
                    icon: Icons.delete_outline_rounded,
                    tooltip: 'Remove image',
                    onTap: onRemove,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.22),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder oldDelegate) => oldDelegate.color != color;
}

/// How the message will look in WhatsApp (sample name "Rahul").
class _PreviewPhone extends StatelessWidget {
  const _PreviewPhone({
    required this.media,
    required this.kind,
    required this.text,
  });

  final ComposeMedia? media;
  final ComposeKind kind;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = media;
    final faded = Colors.white.withValues(alpha: 0.75);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.visibility_outlined,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              'Preview for "Rahul"',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: ChatWallpaper(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      gradient: AppColors.heroGradient,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(4),
                      ),
                      boxShadow: AppShadows.soft(theme.brightness),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (m != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: AspectRatio(
                              aspectRatio: kind.previewAspectRatio,
                              child: Image.memory(m.bytes, fit: BoxFit.cover),
                            ),
                          ),
                        if (text.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                            child: Text(
                              text,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                height: 1.35,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 2, 8, 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                DateFormat('h:mm a').format(DateTime.now()),
                                style: TextStyle(color: faded, fontSize: 10.5),
                              ),
                              const SizedBox(width: 3),
                              Icon(
                                Icons.done_all_rounded,
                                size: 15,
                                color: faded,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.schedule_rounded, size: 16),
      label: Text(label),
      onPressed: onTap,
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.at, required this.onTap});

  final DateTime at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const IconBadge(icon: Icons.calendar_month_rounded, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('EEEE, d MMMM').format(at),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      DateFormat('h:mm a').format(at),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Text(
                'Change',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.name,
    required this.members,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final int members;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected
            ? primary.withValues(alpha: 0.1)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? primary : Colors.transparent,
          width: 1.6,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          onTap: onTap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          leading: const IconBadge(icon: Icons.groups_rounded, size: 40),
          title: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text('$members members'),
          trailing: Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_off_rounded,
            color: selected ? primary : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _InlineHint extends StatelessWidget {
  const _InlineHint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconBadge(icon: icon, size: 40),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    );
  }
}

/// Sticky footer with a summary and the main action.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.saving,
    required this.sendNow,
    required this.recipients,
    required this.when,
    required this.onPressed,
  });

  final bool saving;
  final bool sendNow;
  final int recipients;
  final DateTime when;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        border: Border(
          top: BorderSide(color: theme.dividerTheme.color ?? Colors.black12),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipients == 0
                          ? 'No recipients yet'
                          : '$recipients recipient${recipients == 1 ? '' : 's'}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      sendNow
                          ? 'Sends right away'
                          : DateFormat('d MMM · h:mm a').format(when),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: saving ? null : AppShadows.glow,
                ),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white70,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size(132, 52),
                  ),
                  onPressed: saving ? null : onPressed,
                  icon: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          sendNow
                              ? Icons.send_rounded
                              : Icons.schedule_send_rounded,
                        ),
                  label: Text(sendNow ? 'Start' : 'Schedule'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactPickSheet extends StatefulWidget {
  const _ContactPickSheet({required this.contacts, required this.initial});

  final List<Contact> contacts;
  final Set<String> initial;

  @override
  State<_ContactPickSheet> createState() => _ContactPickSheetState();
}

class _ContactPickSheetState extends State<_ContactPickSheet> {
  late final Set<String> _sel = {...widget.initial};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.contacts
        .where(
          (c) =>
              q.isEmpty ||
              c.name.toLowerCase().contains(q) ||
              c.phoneE164.contains(q),
        )
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search contacts',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final c = list[i];
                  final ok = c.isEligibleForOutreach;
                  return CheckboxListTile(
                    value: _sel.contains(c.id),
                    title: Text(c.name),
                    subtitle: Text(
                      PhoneNormalizer.displayIndia(c.phoneE164) +
                          (ok ? '' : ' · will be skipped'),
                    ),
                    onChanged: (v) => setState(
                      () => v == true ? _sel.add(c.id) : _sel.remove(c.id),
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
                  onPressed: () => Navigator.of(context).pop(_sel),
                  child: Text('Done (${_sel.length})'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
