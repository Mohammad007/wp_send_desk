import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/csv_utils.dart';
import '../../core/utils/downloads_saver.dart';
import '../../core/widgets/premium.dart';
import '../../core/widgets/status_pill.dart';
import 'contact_editor_sheet.dart';
import 'contact_models.dart';
import '../groups/groups_screen.dart';
import 'csv_import_screen.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  String _searchQuery = '';
  OptInStatus? _filterStatus;

  @override
  Widget build(BuildContext context) {
    final contactsAsync = ref.watch(contactsControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          IconButton(
            tooltip: 'Groups',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const GroupsScreen()),
              );
            },
            icon: const Icon(Icons.groups_outlined),
          ),
          IconButton(
            tooltip: 'Export CSV to Downloads',
            onPressed: contactsAsync.valueOrNull?.isNotEmpty == true
                ? () => _exportCsv(contactsAsync.valueOrNull!)
                : null,
            icon: const Icon(Icons.download_rounded),
          ),
          IconButton(
            tooltip: 'Import CSV',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CsvImportScreen(),
                ),
              );
            },
            icon: const Icon(Icons.upload_file_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => _openEditor(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
            ),
          ),
        ],
      ),
      body: contactsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load contacts: $e')),
        data: (contacts) {
          final optedInCount = contacts
              .where((c) => c.optInStatus == OptInStatus.optedIn)
              .length;
          final unknownCount = contacts
              .where((c) => c.optInStatus == OptInStatus.consentUnknown)
              .length;
          final optedOutCount = contacts
              .where((c) => c.optInStatus == OptInStatus.optedOut)
              .length;

          final filtered = _applyFilter(contacts);

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search contacts, numbers, or tags',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    FilterChip(
                      label: Text('All (${contacts.length})'),
                      selected: _filterStatus == null,
                      onSelected: (_) => setState(() => _filterStatus = null),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Opted-in ($optedInCount)'),
                      selected: _filterStatus == OptInStatus.optedIn,
                      onSelected: (_) =>
                          setState(() => _filterStatus = OptInStatus.optedIn),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Consent unknown ($unknownCount)'),
                      selected: _filterStatus == OptInStatus.consentUnknown,
                      onSelected: (_) => setState(
                        () => _filterStatus = OptInStatus.consentUnknown,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text('Opted-out ($optedOutCount)'),
                      selected: _filterStatus == OptInStatus.optedOut,
                      onSelected: (_) =>
                          setState(() => _filterStatus = OptInStatus.optedOut),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: filtered.isEmpty
                    ? EmptyState(
                        icon: Icons.people_alt_rounded,
                        title: contacts.isEmpty
                            ? 'No contacts yet'
                            : 'No matching contacts',
                        message: contacts.isEmpty
                            ? 'Add a contact or import a CSV (name, mobile).'
                            : 'Try a different search or filter.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final contact = filtered[index];
                          final pill = switch (contact.optInStatus) {
                            OptInStatus.optedIn => const StatusPill(
                              label: 'Opted-in',
                              tone: PillTone.success,
                              icon: Icons.check_circle_outline_rounded,
                            ),
                            OptInStatus.consentUnknown => const StatusPill(
                              label: 'Unknown',
                              tone: PillTone.warning,
                              icon: Icons.help_outline_rounded,
                            ),
                            OptInStatus.optedOut => const StatusPill(
                              label: 'Opted-out',
                              tone: PillTone.neutral,
                              icon: Icons.block_rounded,
                            ),
                          };

                          return Card(
                            child: ListTile(
                              onTap: () =>
                                  _openEditor(context, contact: contact),
                              leading: CircleAvatar(
                                child: Text(
                                  contact.name.isNotEmpty
                                      ? contact.name[0].toUpperCase()
                                      : '?',
                                ),
                              ),
                              title: Text(
                                contact.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(contact.phoneE164),
                                  if (contact.tags.isNotEmpty)
                                    Text(
                                      contact.tags.join(' · '),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                ],
                              ),
                              trailing: pill,
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Contact> _applyFilter(List<Contact> contacts) {
    final q = _searchQuery.trim().toLowerCase();
    return contacts.where((c) {
      if (_filterStatus != null && c.optInStatus != _filterStatus) {
        return false;
      }
      if (q.isNotEmpty) {
        return c.name.toLowerCase().contains(q) ||
            c.phoneE164.toLowerCase().contains(q) ||
            c.tags.any((t) => t.toLowerCase().contains(q));
      }
      return true;
    }).toList();
  }

  /// Exports what the list shows (search + filter applied) as
  /// `name,number`. The file can be imported back as-is.
  Future<void> _exportCsv(List<Contact> all) async {
    final list = _applyFilter(all);
    final messenger = ScaffoldMessenger.of(context);
    if (list.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No contacts match the current filter.')),
      );
      return;
    }
    final csv = CsvUtils.encode([
      ['name', 'number'],
      for (final c in list)
        [
          c.name,
          // 10 digits: Excel keeps it readable and import accepts it.
          c.phoneE164.startsWith('+91')
              ? c.phoneE164.substring(3)
              : c.phoneE164,
        ],
    ]);
    try {
      final saved = await DownloadsSaver.saveCsv(
        fileName: DownloadsSaver.timestampedName('contacts', 'csv'),
        csv: csv,
      );
      if (saved == null) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Saved ${list.length} contacts to $saved')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not save CSV: $e')));
    }
  }

  Future<void> _openEditor(BuildContext context, {Contact? contact}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ContactEditorSheet(existing: contact),
    );
  }
}
