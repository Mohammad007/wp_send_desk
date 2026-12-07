import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/widgets/premium.dart';
import 'chat_detail_screen.dart';
import 'chat_import_preview_screen.dart';
import 'chat_widgets.dart';
import 'live_chats_tab.dart';

class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  String _query = '';

  Future<void> _importTxtFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
      allowMultiple: true,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final rawFiles = <({String name, String content})>[];
    for (final file in result.files) {
      String content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else {
        continue;
      }
      rawFiles.add((name: file.name, content: content));
    }
    if (rawFiles.isEmpty || !mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatImportPreviewScreen(files: rawFiles),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final threadsAsync = ref.watch(chatsControllerProvider);
    final dateFmt = DateFormat.yMMMd();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chats'),
          bottom: const PillTabBar(
            tabs: [
              (icon: Icons.forum_rounded, label: 'WhatsApp'),
              (icon: Icons.upload_file_rounded, label: 'Imported'),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IconButton.filledTonal(
                tooltip: 'Import WhatsApp .txt export',
                onPressed: _importTxtFiles,
                icon: const Icon(Icons.file_upload_outlined),
              ),
            ),
          ],
        ),
        body: TabBarView(
          children: [
            const LiveChatsTab(),
            threadsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error loading chats: $e')),
              data: (threads) {
                final filtered = threads.where((t) {
                  if (_query.trim().isEmpty) return true;
                  final q = _query.trim().toLowerCase();
                  return t.title.toLowerCase().contains(q) ||
                      t.sourceFileName.toLowerCase().contains(q);
                }).toList();

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Search imported chats',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? const EmptyState(
                              icon: Icons.upload_file_rounded,
                              title: 'No imported chats',
                              message:
                                  'Import WhatsApp .txt exports to view them on this device.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(indent: 84, endIndent: 12),
                              itemBuilder: (context, index) {
                                final thread = filtered[index];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            ChatDetailScreen(thread: thread),
                                      ),
                                    );
                                  },
                                  leading: ChatAvatar(name: thread.title),
                                  title: Text(
                                    thread.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.description_outlined,
                                          size: 14,
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            '${thread.messageCount} messages · imported ${dateFmt.format(thread.importedAt)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
