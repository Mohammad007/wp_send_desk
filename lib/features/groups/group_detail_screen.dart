import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/evolution_api/evolution_chat_api.dart';
import '../../core/providers.dart';
import '../../core/widgets/premium.dart';
import '../../core/utils/phone_normalizer.dart';
import '../campaigns/campaign_editor_screen.dart';
import '../compose/compose_screen.dart';
import '../contacts/contact_models.dart';
import 'group_csv_importer.dart';
import 'groups_repository.dart';
import 'groups_screen.dart';

class GroupDetailScreen extends ConsumerWidget {
  const GroupDetailScreen({super.key, required this.groupId});

  final String groupId;

  void _refresh(WidgetRef ref) {
    ref.invalidate(groupsProvider);
    ref.invalidate(groupMembersProvider(groupId));
  }

  Future<void> _addFromContacts(
    BuildContext context,
    WidgetRef ref,
    List<Contact> current,
  ) async {
    final all = await ref.read(contactsRepositoryProvider).getAll();
    final have = {for (final c in current) c.id};
    final candidates = all.where((c) => !have.contains(c.id)).toList();
    if (!context.mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All saved contacts are already here.')),
      );
      return;
    }
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MultiPickSheet(
        title: 'Add saved contacts',
        items: [
          for (final c in candidates)
            _PickItem(
              id: c.id,
              title: c.name,
              subtitle: PhoneNormalizer.displayIndia(c.phoneE164),
            ),
        ],
      ),
    );
    if (picked == null || picked.isEmpty) return;
    final n = await ref
        .read(groupsRepositoryProvider)
        .addMembers(groupId, picked);
    _refresh(ref);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Added $n contacts.')));
    }
  }

  Future<void> _addFromChats(BuildContext context, WidgetRef ref) async {
    List<LiveChat> chats;
    try {
      chats = await ref.read(liveChatsProvider.future);
    } on EvolutionApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    }
    // Only individual chats with a visible Indian mobile number.
    final usable = <LiveChat>[];
    for (final c in chats) {
      if (c.isGroup || c.phoneDigits.isEmpty) continue;
      if (PhoneNormalizer.normalizeIndia(c.phoneDigits).isValid) usable.add(c);
    }
    if (!context.mounted) return;
    if (usable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No WhatsApp chats with an Indian number.'),
        ),
      );
      return;
    }
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MultiPickSheet(
        title: 'Add WhatsApp chats',
        items: [
          for (final c in usable)
            _PickItem(
              id: c.remoteJid,
              title: c.displayName,
              subtitle: '+${c.phoneDigits} · ${c.lastMessagePreview}',
            ),
        ],
      ),
    );
    if (picked == null || picked.isEmpty) return;

    final contactsRepo = ref.read(contactsRepositoryProvider);
    final ids = <String>[];
    for (final c in usable.where((c) => picked.contains(c.remoteJid))) {
      final e164 = PhoneNormalizer.normalizeIndia(c.phoneDigits).e164!;
      final name = c.displayName.startsWith('+') ? '' : c.displayName;
      final contact = await contactsRepo.findOrCreateByPhone(
        e164: e164,
        name: name,
        source: 'WhatsApp chat',
      );
      ids.add(contact.id);
    }
    final n = await ref.read(groupsRepositoryProvider).addMembers(groupId, ids);
    await ref.read(contactsControllerProvider.notifier).refresh();
    _refresh(ref);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added $n chats (saved as contacts).')),
      );
    }
  }

  Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final String content;
    if (file.bytes != null) {
      content = utf8.decode(file.bytes!, allowMalformed: true);
    } else if (file.path != null) {
      content = await File(file.path!).readAsString();
    } else {
      return;
    }

    final result = await GroupCsvImporter(
      contacts: ref.read(contactsRepositoryProvider),
      groups: ref.read(groupsRepositoryProvider),
      testNumbers: ref.read(testNumbersRepositoryProvider),
    ).import(groupId: groupId, csvContent: content);
    await ref.read(contactsControllerProvider.notifier).refresh();
    _refresh(ref);
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        Widget line(IconData icon, Color color, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(text)),
            ],
          ),
        );
        final scheme = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(
            result.headerError == null ? 'CSV imported' : 'Could not import',
          ),
          content: result.headerError != null
              ? Text(result.headerError!)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    line(
                      Icons.check_circle_rounded,
                      scheme.primary,
                      '${result.added} added to the group',
                    ),
                    if (result.alreadyInGroup > 0)
                      line(
                        Icons.people_alt_outlined,
                        scheme.onSurfaceVariant,
                        '${result.alreadyInGroup} already in the group (skipped)',
                      ),
                    if (result.repeatedInFile > 0)
                      line(
                        Icons.copy_rounded,
                        scheme.onSurfaceVariant,
                        '${result.repeatedInFile} repeated in the file (skipped)',
                      ),
                    if (result.invalid > 0)
                      line(
                        Icons.error_outline_rounded,
                        scheme.error,
                        '${result.invalid} rows with an invalid mobile number',
                      ),
                    if (result.generated > 0)
                      line(
                        Icons.block_rounded,
                        scheme.error,
                        '${result.generated} generated test numbers (not added)',
                      ),
                  ],
                ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(groupsProvider).valueOrNull ?? const [];
    ContactGroup? group;
    for (final g in groups) {
      if (g.id == groupId) group = g;
    }
    final membersAsync = ref.watch(groupMembersProvider(groupId));
    final members = membersAsync.valueOrNull ?? const <Contact>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(group?.name ?? 'Group'),
        actions: [
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_outlined),
            onPressed: group == null
                ? null
                : () async {
                    final name = await showGroupNameDialog(
                      context,
                      initial: group!.name,
                      title: 'Rename group',
                    );
                    if (name == null || name.isEmpty) return;
                    await ref
                        .read(groupsRepositoryProvider)
                        .rename(groupId, name);
                    _refresh(ref);
                  },
          ),
          IconButton(
            tooltip: 'Delete group',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete group?'),
                  content: const Text(
                    'Contacts stay saved; only the group is removed.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              await ref.read(groupsRepositoryProvider).delete(groupId);
              ref.invalidate(groupsProvider);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _addFromContacts(context, ref, members),
                    icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                    label: const Text('Contacts'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _addFromChats(context, ref),
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('Chats'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _importCsv(context, ref),
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: const Text('CSV'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: members.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ComposeScreen(initialGroupId: groupId),
                            ),
                          ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Send now'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: members.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  CampaignEditorScreen(initialGroupId: groupId),
                            ),
                          ),
                    icon: const Icon(Icons.schedule_send_outlined, size: 18),
                    label: const Text('Schedule'),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 24),
          Expanded(
            child: membersAsync.isLoading && members.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : members.isEmpty
                ? const EmptyState(
                    icon: Icons.person_add_alt_1_rounded,
                    title: 'No members yet',
                    message: 'Add saved contacts or WhatsApp chats above.',
                  )
                : ListView.builder(
                    itemCount: members.length,
                    itemBuilder: (context, i) {
                      final c = members[i];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                          ),
                        ),
                        title: Text(c.name),
                        subtitle: Text(
                          PhoneNormalizer.displayIndia(c.phoneE164) +
                              (c.isEligibleForOutreach
                                  ? ''
                                  : ' · will be skipped (${c.exclusionReason})'),
                        ),
                        trailing: IconButton(
                          tooltip: 'Remove from group',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () async {
                            await ref
                                .read(groupsRepositoryProvider)
                                .removeMember(groupId, c.id);
                            _refresh(ref);
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PickItem {
  const _PickItem({required this.id, required this.title, this.subtitle = ''});
  final String id;
  final String title;
  final String subtitle;
}

class _MultiPickSheet extends StatefulWidget {
  const _MultiPickSheet({required this.title, required this.items});

  final String title;
  final List<_PickItem> items;

  @override
  State<_MultiPickSheet> createState() => _MultiPickSheetState();
}

class _MultiPickSheetState extends State<_MultiPickSheet> {
  final Set<String> _selected = {};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final visible = widget.items
        .where(
          (i) =>
              q.isEmpty ||
              i.title.toLowerCase().contains(q) ||
              i.subtitle.toLowerCase().contains(q),
        )
        .toList();
    final allVisibleSelected =
        visible.isNotEmpty && visible.every((i) => _selected.contains(i.id));

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: [
            ListTile(
              title: Text(
                widget.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              trailing: TextButton(
                onPressed: () => setState(() {
                  if (allVisibleSelected) {
                    _selected.removeAll(visible.map((i) => i.id));
                  } else {
                    _selected.addAll(visible.map((i) => i.id));
                  }
                }),
                child: Text(allVisibleSelected ? 'Clear' : 'Select all'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: visible.length,
                itemBuilder: (context, i) {
                  final item = visible[i];
                  return CheckboxListTile(
                    value: _selected.contains(item.id),
                    title: Text(item.title),
                    subtitle: item.subtitle.isEmpty
                        ? null
                        : Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selected.add(item.id);
                      } else {
                        _selected.remove(item.id);
                      }
                    }),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(_selected),
                  child: Text('Add (${_selected.length})'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
