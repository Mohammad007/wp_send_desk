import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/evolution_api/evolution_chat_api.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/premium.dart';
import 'chat_widgets.dart';
import 'live_chat_detail_screen.dart';

/// Lists every chat on the connected WhatsApp number (read-only).
class LiveChatsTab extends ConsumerStatefulWidget {
  const LiveChatsTab({super.key});

  @override
  ConsumerState<LiveChatsTab> createState() => _LiveChatsTabState();
}

enum _ChatFilter { all, unread, people, groups }

class _LiveChatsTabState extends ConsumerState<LiveChatsTab> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  _ChatFilter _filter = _ChatFilter.all;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(liveChatsProvider);
    await ref.read(liveChatsProvider.future).catchError((_) => <LiveChat>[]);
  }

  @override
  Widget build(BuildContext context) {
    final chatsAsync = ref.watch(liveChatsProvider);

    return chatsAsync.when(
      loading: () => const _LoadingList(),
      error: (e, _) => EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load chats',
        message: e is EvolutionApiException ? e.message : e.toString(),
        action: FilledButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ),
      data: (chats) {
        final q = _query.trim().toLowerCase();
        int count(_ChatFilter f) => chats.where((c) => _matches(c, f)).length;
        final filtered = chats.where((c) {
          if (!_matches(c, _filter)) return false;
          if (q.isEmpty) return true;
          return c.displayName.toLowerCase().contains(q) ||
              c.phoneDigits.contains(q) ||
              c.lastMessagePreview.toLowerCase().contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Search name, number or message',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() {
                            _searchCtrl.clear();
                            _query = '';
                          }),
                        ),
                ),
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final f in _ChatFilter.values) ...[
                    _FilterPill(
                      label: switch (f) {
                        _ChatFilter.all => 'All',
                        _ChatFilter.unread => 'Unread',
                        _ChatFilter.people => 'People',
                        _ChatFilter.groups => 'Groups',
                      },
                      count: count(f),
                      selected: _filter == f,
                      onTap: () => setState(() => _filter = f),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            _CountInfo(stats: ref.read(evolutionChatApiProvider).lastStats),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: filtered.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 60),
                          EmptyState(
                            icon: Icons.forum_rounded,
                            title: 'No chats found',
                            message: 'Try another search or filter.',
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const Divider(indent: 84, endIndent: 12),
                        itemBuilder: (context, i) =>
                            _LiveChatTile(chat: filtered[i], query: q),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  bool _matches(LiveChat c, _ChatFilter f) => switch (f) {
    _ChatFilter.all => true,
    _ChatFilter.unread => c.unreadCount > 0,
    _ChatFilter.people => !c.isGroup,
    _ChatFilter.groups => c.isGroup,
  };
}

/// "384 chats" line that opens a breakdown of how the count was made.
class _CountInfo extends StatelessWidget {
  const _CountInfo({required this.stats});

  final ChatCountStats? stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    if (s == null) return const SizedBox(height: 4);
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _CountSheet(stats: s),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
        child: Row(
          children: [
            Text(
              '${s.shown} chats',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              'How is this counted?',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _CountSheet extends StatelessWidget {
  const _CountSheet({required this.stats});

  final ChatCountStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(
      String label,
      int value, {
      bool minus = false,
      bool bold = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: bold ? const TextStyle(fontWeight: FontWeight.w800) : null,
            ),
          ),
          Text(
            '${minus ? '− ' : ''}$value',
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: minus ? theme.colorScheme.error : null,
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Chat count',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            row('Chats stored on the server', stats.fromServer),
            row('Contacts with no messages', stats.emptyHidden, minus: true),
            row('Status / channels', stats.systemHidden, minus: true),
            row('Same number saved twice', stats.duplicatesMerged, minus: true),
            const Divider(height: 20),
            row('Shown in All', stats.shown, bold: true),
            row('  of which groups', stats.groups),
            row('  people without visible number', stats.hiddenNumber),
            const SizedBox(height: 10),
            Text(
              'Archived chats are included. WhatsApp can hide a person\'s '
              'number (privacy ID), so two chats with the same person '
              'cannot always be joined.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        gradient: selected ? AppColors.heroGradient : null,
        color: selected
            ? null
            : (isDark ? AppColors.darkSurfaceVariant : Colors.white),
        borderRadius: BorderRadius.circular(22),
        border: selected
            ? null
            : Border.all(color: theme.dividerTheme.color ?? Colors.black12),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: selected
                        ? Colors.white
                        : theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.22)
                        : theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? Colors.white
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveChatTile extends StatelessWidget {
  const _LiveChatTile({required this.chat, required this.query});

  final LiveChat chat;
  final String query;

  String _time(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    if (DateUtils.isSameDay(t, now)) return DateFormat('h:mm a').format(t);
    if (DateUtils.isSameDay(t, now.subtract(const Duration(days: 1)))) {
      return 'Yesterday';
    }
    if (now.difference(t).inDays < 7) return DateFormat.E().format(t);
    return DateFormat('dd/MM/yy').format(t);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = chat.unreadCount > 0;
    final subtle = theme.colorScheme.onSurfaceVariant;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LiveChatDetailScreen(chat: chat),
        ),
      ),
      leading: Hero(
        tag: 'avatar_${chat.remoteJid}',
        child: ChatAvatar(
          name: chat.displayName,
          imageUrl: chat.profilePicUrl,
          isGroup: chat.isGroup,
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              chat.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: unread ? FontWeight.w800 : FontWeight.w700,
                fontSize: 16,
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _time(chat.lastMessageAt),
            style: TextStyle(
              fontSize: 12,
              fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
              color: unread ? theme.colorScheme.primary : subtle,
            ),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            if (chat.lastMessageFromMe) ...[
              Icon(Icons.done_all_rounded, size: 16, color: subtle),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                chat.lastMessagePreview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: unread ? theme.colorScheme.onSurface : subtle,
                  fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (unread)
              Container(
                margin: const EdgeInsets.only(left: 8),
                constraints: const BoxConstraints(minWidth: 22),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  chat.unreadCount > 99 ? '99+' : '${chat.unreadCount}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shimmer-free skeleton rows while chats load.
class _LoadingList extends StatelessWidget {
  const _LoadingList();

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.07);
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 70, 20, 0),
      itemCount: 8,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: base, shape: BoxShape.circle),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(120.0 + (i % 3) * 30, 13),
                  const SizedBox(height: 8),
                  bar(200.0 - (i % 4) * 25, 11),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
