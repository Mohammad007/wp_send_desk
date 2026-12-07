import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/status_pill.dart';
import '../contacts/contact_models.dart';
import 'compose_models.dart';
import 'review_confirm_screen.dart';

enum _RecipientTab { eligible, excluded, all }

class RecipientPickerScreen extends ConsumerStatefulWidget {
  const RecipientPickerScreen({
    super.key,
    required this.isTemplate,
    required this.templateName,
    required this.templateLanguage,
    required this.templateBodyPreview,
    required this.templateParameters,
    required this.freeformText,
    this.media,
    this.initialGroupId,
  });

  final bool isTemplate;
  final String templateName;
  final String templateLanguage;
  final String templateBodyPreview;
  final List<String> templateParameters;
  final String freeformText;
  final ComposeMedia? media;

  /// Group whose members are pre-selected (from Group → Send now).
  final String? initialGroupId;

  @override
  ConsumerState<RecipientPickerScreen> createState() =>
      _RecipientPickerScreenState();
}

class _RecipientPickerScreenState extends ConsumerState<RecipientPickerScreen> {
  _RecipientTab _tab = _RecipientTab.eligible;
  String _search = '';
  String? _selectedTag;
  final Set<String> _selectedContactIds = {};
  final Set<String> _selectedGroupIds = {};
  Map<String, Set<String>> _groupMembers = {};

  @override
  void initState() {
    super.initState();
    _loadGroups();
  }

  Future<void> _loadGroups() async {
    final repo = ref.read(groupsRepositoryProvider);
    final groups = await repo.getAll();
    final map = <String, Set<String>>{};
    for (final g in groups) {
      map[g.id] = {for (final c in await repo.getMembers(g.id)) c.id};
    }
    if (!mounted) return;
    setState(() {
      _groupMembers = map;
      final initial = widget.initialGroupId;
      if (initial != null && map.containsKey(initial)) {
        _toggleGroup(initial, true);
      }
    });
  }

  void _toggleGroup(String groupId, bool select) {
    final contacts = ref.read(contactsControllerProvider).valueOrNull ?? [];
    final eligible = {
      for (final c in contacts)
        if (c.isEligibleForOutreach) c.id,
    };
    final members = _groupMembers[groupId] ?? const <String>{};
    if (select) {
      _selectedGroupIds.add(groupId);
      _selectedContactIds.addAll(members.where(eligible.contains));
    } else {
      _selectedGroupIds.remove(groupId);
      final stillCovered = {
        for (final g in _selectedGroupIds) ...?_groupMembers[g],
      };
      _selectedContactIds.removeWhere(
        (id) => members.contains(id) && !stillCovered.contains(id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsControllerProvider).valueOrNull ?? [];
    final groups = ref.watch(groupsProvider).valueOrNull ?? const [];

    final allTags = <String>{for (final c in contacts) ...c.tags}.toList()
      ..sort();

    final eligibleContacts = contacts
        .where((c) => c.isEligibleForOutreach)
        .toList();
    final excludedContacts = contacts
        .where((c) => !c.isEligibleForOutreach)
        .toList();

    bool matchesSearchAndTag(Contact c) {
      if (_selectedTag != null && !c.tags.contains(_selectedTag)) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.trim().toLowerCase();
        return c.name.toLowerCase().contains(q) ||
            c.phoneE164.toLowerCase().contains(q);
      }
      return true;
    }

    final filteredEligible = eligibleContacts
        .where(matchesSearchAndTag)
        .toList();
    final filteredExcluded = excludedContacts
        .where(matchesSearchAndTag)
        .toList();
    final filteredAll = contacts.where(matchesSearchAndTag).toList();

    final totalSelected = _selectedContactIds.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Select Recipients')),
      body: SafeArea(
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('Eligible (${eligibleContacts.length})'),
                    selected: _tab == _RecipientTab.eligible,
                    onSelected: (_) =>
                        setState(() => _tab = _RecipientTab.eligible),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('Excluded (${excludedContacts.length})'),
                    selected: _tab == _RecipientTab.excluded,
                    onSelected: (_) =>
                        setState(() => _tab = _RecipientTab.excluded),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('All (${contacts.length})'),
                    selected: _tab == _RecipientTab.all,
                    onSelected: (_) => setState(() => _tab = _RecipientTab.all),
                  ),
                ],
              ),
            ),
            if (groups.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Row(
                  children: [
                    const Icon(Icons.groups_outlined, size: 18),
                    const SizedBox(width: 6),
                    for (final g in groups) ...[
                      FilterChip(
                        label: Text('${g.name} (${g.memberCount})'),
                        selected: _selectedGroupIds.contains(g.id),
                        onSelected: (v) =>
                            setState(() => _toggleGroup(g.id, v)),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search recipients...',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  if (allTags.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    DropdownButton<String?>(
                      value: _selectedTag,
                      hint: const Text('Tag'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All tags'),
                        ),
                        ...allTags.map(
                          (t) => DropdownMenuItem<String?>(
                            value: t,
                            child: Text(t),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _selectedTag = v),
                    ),
                  ],
                ],
              ),
            ),
            if (_tab == _RecipientTab.eligible)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: filteredEligible.isEmpty
                          ? null
                          : () {
                              setState(() {
                                for (final c in filteredEligible) {
                                  _selectedContactIds.add(c.id);
                                }
                              });
                            },
                      icon: const Icon(Icons.select_all_rounded, size: 18),
                      label: Text(
                        'Select all eligible (${filteredEligible.length})',
                      ),
                    ),
                    if (_selectedContactIds.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() => _selectedContactIds.clear());
                        },
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: switch (_tab) {
                _RecipientTab.eligible => _buildContactList(
                  filteredEligible,
                  selectable: true,
                ),
                _RecipientTab.excluded => _buildContactList(
                  filteredExcluded,
                  selectable: false,
                ),
                _RecipientTab.all => _buildContactList(
                  filteredAll,
                  selectable: true,
                ),
              },
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Selected: $totalSelected',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: totalSelected == 0
                        ? null
                        : () {
                            final selectedContacts = eligibleContacts
                                .where(
                                  (c) => _selectedContactIds.contains(c.id),
                                )
                                .toList();

                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ReviewConfirmScreen(
                                  selectedContacts: selectedContacts,
                                  excludedContacts: excludedContacts,
                                  isTemplate: widget.isTemplate,
                                  templateName: widget.templateName,
                                  templateLanguage: widget.templateLanguage,
                                  templateBodyPreview:
                                      widget.templateBodyPreview,
                                  templateParameters: widget.templateParameters,
                                  freeformText: widget.freeformText,
                                  media: widget.media,
                                ),
                              ),
                            );
                          },
                    child: const Text('Next: Review →'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactList(List<Contact> items, {required bool selectable}) {
    if (items.isEmpty) {
      return const Center(child: Text('No contacts in this view.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final c = items[index];
        final canSelect = selectable && c.isEligibleForOutreach;
        final checked = _selectedContactIds.contains(c.id);
        return Card(
          child: CheckboxListTile(
            value: canSelect ? checked : false,
            onChanged: canSelect
                ? (v) {
                    setState(() {
                      if (v == true) {
                        _selectedContactIds.add(c.id);
                      } else {
                        _selectedContactIds.remove(c.id);
                      }
                    });
                  }
                : null,
            title: Text(c.name),
            subtitle: Text(
              c.isEligibleForOutreach
                  ? c.phoneE164
                  : '${c.phoneE164} · Excluded (${c.exclusionReason})',
            ),
            secondary: c.isEligibleForOutreach
                ? const StatusPill(label: 'Eligible', tone: PillTone.success)
                : StatusPill(label: c.exclusionReason, tone: PillTone.warning),
          ),
        );
      },
    );
  }
}
