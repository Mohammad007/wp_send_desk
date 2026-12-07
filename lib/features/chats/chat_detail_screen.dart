import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/premium.dart';
import 'chat_models.dart';
import 'chat_widgets.dart';

/// Viewer for a locally imported WhatsApp `.txt` export.
class ChatDetailScreen extends ConsumerStatefulWidget {
  const ChatDetailScreen({super.key, required this.thread});

  final ChatThread thread;

  @override
  ConsumerState<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends ConsumerState<ChatDetailScreen> {
  final _searchCtrl = TextEditingController();
  String _search = '';
  bool _searching = false;
  late Future<List<ChatMessage>> _messagesFuture;

  @override
  void initState() {
    super.initState();
    _messagesFuture = ref
        .read(chatsControllerProvider.notifier)
        .loadMessages(widget.thread.id);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isOperator(ChatMessage m) =>
      widget.thread.operatorSenderName.isNotEmpty &&
      m.senderName == widget.thread.operatorSenderName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final thread = widget.thread;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        shape: Border(
          bottom: BorderSide(color: theme.dividerTheme.color ?? Colors.black12),
        ),
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search in chat…',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _search = v),
              )
            : Row(
                children: [
                  ChatAvatar(name: thread.title, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          thread.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          '${thread.messageCount} messages · imported',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _searchCtrl.clear();
                _search = '';
              }
            }),
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ChatWallpaper(
        child: FutureBuilder<List<ChatMessage>>(
          future: _messagesFuture,
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final q = _search.trim().toLowerCase();
            final all = snap.data!;
            final list = q.isEmpty
                ? all
                : all
                      .where(
                        (m) =>
                            m.content.toLowerCase().contains(q) ||
                            m.senderName.toLowerCase().contains(q),
                      )
                      .toList();

            if (list.isEmpty) {
              return EmptyState(
                icon: Icons.search_off_rounded,
                title: q.isEmpty ? 'No messages' : 'No matches',
                message: q.isEmpty ? null : 'Nothing matches "$_search".',
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
              itemCount: list.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) return _SourceBanner(thread: thread);
                final idx = i - 1;
                final msg = list[idx];

                if (msg.isUnsupportedLine) {
                  return Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warningBg.withValues(
                          alpha: isDark ? 0.15 : 0.95,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        msg.content,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.warningFg,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }

                final prev = idx > 0 ? list[idx - 1] : null;
                final next = idx + 1 < list.length ? list[idx + 1] : null;
                bool sameRun(ChatMessage? o) =>
                    o != null &&
                    !o.isUnsupportedLine &&
                    o.senderName == msg.senderName &&
                    DateUtils.isSameDay(o.timestamp, msg.timestamp);
                final showDay =
                    prev == null ||
                    !DateUtils.isSameDay(prev.timestamp, msg.timestamp);
                final mine = _isOperator(msg);

                return Column(
                  children: [
                    if (showDay) DayDivider(date: msg.timestamp),
                    MessageBubble(
                      text: msg.content,
                      mine: mine,
                      time: msg.timestamp,
                      senderName: mine ? null : msg.senderName,
                      isFirstInGroup: showDay || !sameRun(prev),
                      isLastInGroup: !sameRun(next),
                      highlight: q.isEmpty ? null : q,
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SourceBanner extends StatelessWidget {
  const _SourceBanner({required this.thread});

  final ChatThread thread;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Container(
        margin: const EdgeInsets.only(bottom: 8, top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 340),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkSurfaceVariant
              : AppColors.primaryContainer.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Imported on this device from ${thread.sourceFileName}'
                '${thread.operatorSenderName.isNotEmpty ? ' · You: ${thread.operatorSenderName}' : ''}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? null : AppColors.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
