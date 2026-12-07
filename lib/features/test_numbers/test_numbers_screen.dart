import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/downloads_saver.dart';
import '../../core/utils/phone_normalizer.dart';
import '../../core/widgets/status_pill.dart';
import '../contacts/contact_models.dart';
import '../groups/groups_repository.dart';
import 'test_number_generator.dart';
import 'test_number_models.dart';

class TestNumbersScreen extends ConsumerStatefulWidget {
  const TestNumbersScreen({super.key});

  @override
  ConsumerState<TestNumbersScreen> createState() => _TestNumbersScreenState();
}

class _TestNumbersScreenState extends ConsumerState<TestNumbersScreen> {
  final _countryCodeController = TextEditingController(text: '91');
  final _inputController = TextEditingController();
  final _generator = TestNumberGenerator();

  int _selectedPreset = 10;
  bool _excludeOriginal = true;
  String? _error;
  List<SyntheticTestNumber> _generated = [];

  NumberVerificationStatus? _filter;
  bool _isVerifying = false;
  bool _stopVerifyRequested = false;
  int _verifiedProgress = 0;

  @override
  void dispose() {
    _countryCodeController.dispose();
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _error = null;
      _filter = null;
    });
    try {
      final result = _generator.generate(
        input: _inputController.text,
        count: _selectedPreset,
        excludeOriginal: _excludeOriginal,
      );
      await ref
          .read(testNumbersRepositoryProvider)
          .saveBatch(result.batch, result.numbers);
      if (!mounted) return;
      setState(() => _generated = result.numbers);
    } on ArgumentError catch (e) {
      setState(() => _error = e.message?.toString() ?? 'Invalid input');
    }
  }

  Future<void> _verifyOnWhatsApp() async {
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null || !settings.isConfigured) {
      setState(() {
        _error =
            'Configure Evolution API in Settings before verifying numbers.';
      });
      return;
    }
    final apiKey = await ref.read(secretStorageProvider).readToken();
    if (apiKey == null || apiKey.isEmpty) {
      setState(() {
        _error = 'API Key missing. Reconfigure Evolution API in Settings.';
      });
      return;
    }

    final cc = _countryCodeController.text.replaceAll(RegExp(r'\D'), '');
    setState(() {
      _error = null;
      _isVerifying = true;
      _stopVerifyRequested = false;
      _verifiedProgress = 0;
    });

    final client = ref.read(evolutionApiClientProvider);
    final repo = ref.read(testNumbersRepositoryProvider);
    final updated = List<SyntheticTestNumber>.from(_generated);
    const chunkSize = 50;

    try {
      for (var start = 0; start < updated.length; start += chunkSize) {
        if (_stopVerifyRequested || !mounted) break;
        final end = (start + chunkSize).clamp(0, updated.length);
        final chunk = updated.sublist(start, end);
        final queryNumbers = chunk.map((n) => '$cc${n.fullDigits}').toList();

        final results = await client.checkWhatsAppNumbers(
          baseUrl: settings.apiBaseUrl,
          instanceName: settings.instanceName,
          apiKey: apiKey,
          numbers: queryNumbers,
        );

        final byNumber = <String, WhatsAppNumberCheckResult>{
          for (final r in results) r.number.replaceAll(RegExp(r'\D'), ''): r,
        };

        for (var i = start; i < end; i++) {
          final item = updated[i];
          final fullQuery = '$cc${item.fullDigits}';
          final match = byNumber[fullQuery] ?? byNumber[item.fullDigits];
          if (match != null) {
            updated[i] = item.copyWith(
              verificationStatus: match.exists
                  ? NumberVerificationStatus.registered
                  : NumberVerificationStatus.notRegistered,
              whatsappJid: match.jid,
            );
          } else {
            updated[i] = item.copyWith(
              verificationStatus: NumberVerificationStatus.notRegistered,
            );
          }
        }

        await repo.updateVerifications(updated.sublist(start, end));
        if (!mounted) return;
        setState(() {
          _generated = List<SyntheticTestNumber>.from(updated);
          _verifiedProgress = end;
        });
      }
    } on EvolutionApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) {
        setState(() => _isVerifying = false);
      }
    }
  }

  List<SyntheticTestNumber> get _filteredNumbers {
    if (_filter == null) return _generated;
    return _generated.where((n) => n.verificationStatus == _filter).toList();
  }

  Future<void> _copyFiltered() async {
    final list = _filteredNumbers;
    final text = list.map((n) => n.fullDigits).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied ${list.length} numbers.')));
  }

  Future<void> _exportCsv() async {
    final list = _filteredNumbers;
    final csv = TestNumberGenerator.exportCsv(list);
    try {
      final saved = await DownloadsSaver.saveCsv(
        fileName: DownloadsSaver.timestampedName('test_numbers', 'csv'),
        csv: csv,
      );
      if (!mounted || saved == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${list.length} numbers to $saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save CSV: $e')));
    }
  }

  Future<void> _moveToGroup() async {
    final registered = _generated
        .where(
          (n) => n.verificationStatus == NumberVerificationStatus.registered,
        )
        .toList();
    final candidates = registered.isNotEmpty ? registered : _filteredNumbers;
    if (candidates.isEmpty) return;

    final groupsRepo = ref.read(groupsRepositoryProvider);
    final groups = await groupsRepo.getAll();
    if (!mounted) return;

    String? selectedGroupId = groups.isNotEmpty ? groups.first.id : null;
    final newGroupController = TextEditingController();
    var createNew = groups.isEmpty;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Move Numbers to Group'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  registered.isNotEmpty
                      ? 'Moving ${candidates.length} WhatsApp-verified number(s) to a group.'
                      : 'Moving ${candidates.length} number(s) from current view to a group.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                if (groups.isNotEmpty) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Create new group'),
                    value: createNew,
                    onChanged: (v) => setDialogState(() => createNew = v),
                  ),
                  const SizedBox(height: 8),
                ],
                if (createNew)
                  TextField(
                    controller: newGroupController,
                    decoration: const InputDecoration(
                      labelText: 'New Group Name *',
                      hintText: 'e.g. Verified Leads',
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: selectedGroupId,
                    decoration: const InputDecoration(
                      labelText: 'Select Group',
                    ),
                    items: groups
                        .map(
                          (g) => DropdownMenuItem(
                            value: g.id,
                            child: Text('${g.name} (${g.memberCount})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDialogState(() => selectedGroupId = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (createNew && newGroupController.text.trim().isEmpty) {
                  return;
                }
                if (!createNew && selectedGroupId == null) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Move'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      newGroupController.dispose();
      return;
    }

    late final ContactGroup targetGroup;
    if (createNew) {
      targetGroup = await groupsRepo.create(newGroupController.text.trim());
    } else {
      targetGroup = groups.firstWhere((g) => g.id == selectedGroupId);
    }
    newGroupController.dispose();

    final cc = _countryCodeController.text.replaceAll(RegExp(r'\D'), '');
    final contactsRepo = ref.read(contactsRepositoryProvider);
    final now = DateTime.now();
    const uuid = Uuid();
    final contactIds = <String>[];
    final movedIds = <String>[];

    for (final n in candidates) {
      final norm = PhoneNormalizer.normalize(
        n.fullDigits,
        explicitCountryCode: cc.isNotEmpty ? cc : null,
      );
      final e164 = norm.e164 ?? '+$cc${n.fullDigits}';
      var existing = await contactsRepo.getByPhone(e164);
      if (existing == null) {
        existing = Contact(
          id: uuid.v4(),
          name: e164,
          phoneE164: e164,
          optInStatus:
              n.verificationStatus == NumberVerificationStatus.registered
              ? OptInStatus.optedIn
              : OptInStatus.consentUnknown,
          optInSource:
              n.verificationStatus == NumberVerificationStatus.registered
              ? 'WhatsApp Verified'
              : 'Test Number Generator',
          optInDate: now.toIso8601String().split('T').first,
          tags: [
            if (n.verificationStatus == NumberVerificationStatus.registered)
              'whatsapp-verified',
          ],
          createdAt: now,
          updatedAt: now,
        );
        await contactsRepo.upsertContact(existing);
      }
      contactIds.add(existing.id);
      movedIds.add(n.id);
    }

    await groupsRepo.addMembers(targetGroup.id, contactIds);
    await ref.read(testNumbersRepositoryProvider).deleteNumbers(movedIds);
    await ref.read(contactsControllerProvider.notifier).refresh();
    ref.invalidate(groupsProvider);

    if (!mounted) return;
    setState(() {
      _generated = _generated.where((n) => !movedIds.contains(n.id)).toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Moved ${movedIds.length} number(s) to "${targetGroup.name}".',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filteredNumbers;
    final registeredCount = _generated
        .where(
          (n) => n.verificationStatus == NumberVerificationStatus.registered,
        )
        .length;
    final notRegisteredCount = _generated
        .where(
          (n) => n.verificationStatus == NumberVerificationStatus.notRegistered,
        )
        .length;

    return Scaffold(
      appBar: AppBar(title: const Text('Test Number Generator')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.science_outlined,
                        color: AppColors.onPrimaryContainer,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Number Generator & WhatsApp Verifier',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Preserves the first 6 digits and generates unique random 4-digit suffixes without replacement. Verify active WhatsApp accounts via Evolution API.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 88,
                  child: TextField(
                    controller: _countryCodeController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'CC',
                      hintText: '91',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    keyboardType: TextInputType.number,
                    maxLength: 10,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: '10-digit base number *',
                      hintText: 'e.g. 9876543210',
                      errorText: _error,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Quantity',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: TestNumberGenerator.presets
                  .map((p) => ButtonSegment(value: p, label: Text('$p')))
                  .toList(),
              selected: {_selectedPreset},
              onSelectionChanged: (s) {
                setState(() => _selectedPreset = s.first);
              },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Exclude original input number'),
              value: _excludeOriginal,
              onChanged: (v) => setState(() => _excludeOriginal = v),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isVerifying ? null : _generate,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Generate'),
            ),
            if (_generated.isNotEmpty) ...[
              const SizedBox(height: 12),
              if (_isVerifying) ...[
                LinearProgressIndicator(
                  value: _generated.isEmpty
                      ? 0
                      : _verifiedProgress / _generated.length,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() => _stopVerifyRequested = true);
                  },
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: AppColors.errorFg,
                  ),
                  label: Text(
                    'Stop Verifying ($_verifiedProgress / ${_generated.length})',
                    style: const TextStyle(color: AppColors.errorFg),
                  ),
                ),
              ] else
                FilledButton.tonalIcon(
                  onPressed: _verifyOnWhatsApp,
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text('Verify on WhatsApp (${_generated.length})'),
                ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('All (${_generated.length})'),
                      selected: _filter == null,
                      onSelected: (_) => setState(() => _filter = null),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('On WhatsApp ($registeredCount)'),
                      selected: _filter == NumberVerificationStatus.registered,
                      onSelected: (_) => setState(
                        () => _filter = NumberVerificationStatus.registered,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Not on WhatsApp ($notRegisteredCount)'),
                      selected:
                          _filter == NumberVerificationStatus.notRegistered,
                      onSelected: (_) => setState(
                        () => _filter = NumberVerificationStatus.notRegistered,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: filtered.isEmpty ? null : _copyFiltered,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text('Copy (${filtered.length})'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: filtered.isEmpty ? null : _exportCsv,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Export CSV'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed:
                    (_isVerifying || (registeredCount == 0 && filtered.isEmpty))
                    ? null
                    : _moveToGroup,
                icon: const Icon(Icons.drive_file_move_outlined, size: 18),
                label: Text(
                  registeredCount > 0
                      ? 'Move WhatsApp Numbers to Group ($registeredCount)'
                      : 'Move Numbers to Group (${filtered.length})',
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < filtered.length; i++) ...[
                Card(
                  child: ListTile(
                    dense: true,
                    leading: Text('${i + 1}'),
                    title: Text(
                      filtered[i].fullDigits,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(filtered[i].effectiveStatusLabel),
                    trailing: switch (filtered[i].verificationStatus) {
                      NumberVerificationStatus.registered => const StatusPill(
                        label: 'On WhatsApp',
                        tone: PillTone.success,
                      ),
                      NumberVerificationStatus.notRegistered =>
                        const StatusPill(
                          label: 'Not Found',
                          tone: PillTone.error,
                        ),
                      NumberVerificationStatus.unverified => const StatusPill(
                        label: 'Unverified',
                        tone: PillTone.neutral,
                      ),
                    },
                  ),
                ),
                const SizedBox(height: 6),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
