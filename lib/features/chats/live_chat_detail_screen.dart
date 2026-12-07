import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/evolution_api/evolution_chat_api.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/premium.dart';
import 'chat_widgets.dart';

/// Read-only message history of one chat, loaded page by page from
/// Evolution API (newest at the bottom, older pages on scroll up).
class LiveChatDetailScreen extends ConsumerStatefulWidget {
  const LiveChatDetailScreen({super.key, required this.chat});

  final LiveChat chat;

  @override
  ConsumerState<LiveChatDetailScreen> createState() =>
      _LiveChatDetailScreenState();
}

class _LiveChatDetailScreenState extends ConsumerState<LiveChatDetailScreen> {
  final _scroll = ScrollController();

  /// Newest first, the order the server returns; the list is reversed.
  final List<LiveMessage> _messages = [];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;
  bool _showJump = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent - 200) _loadMore();
      final jump = pos.pixels > 400;
      if (jump != _showJump) setState(() => _showJump = jump);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    final settings = ref.read(settingsControllerProvider).valueOrNull;
    if (settings == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apiKey = await ref.read(secretStorageProvider).readToken() ?? '';
      final page = await ref
          .read(evolutionChatApiProvider)
          .fetchMessages(
            baseUrl: settings.apiBaseUrl,
            instanceName: settings.instanceName,
            apiKey: apiKey,
            remoteJid: widget.chat.remoteJid,
            page: _page + 1,
          );
      if (!mounted) return;
      final known = _messages.map((m) => m.id).toSet();
      setState(() {
        _page = page.currentPage;
        _hasMore = page.hasMore && page.messages.isNotEmpty;
        _messages.addAll(page.messages.where((m) => known.add(m.id)));
      });
    } on EvolutionApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showInfo() {
    final chat = widget.chat;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatAvatar(
                name: chat.displayName,
                imageUrl: chat.profilePicUrl,
                isGroup: chat.isGroup,
                size: 88,
              ),
              const SizedBox(height: 14),
              Text(
                chat.displayName,
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              if (chat.phoneDigits.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '+${chat.phoneDigits}',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _InfoStat(
                      label: 'Messages loaded',
                      value: '${_messages.length}',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _InfoStat(
                      label: 'Type',
                      value: chat.isGroup ? 'Group' : 'Person',
                    ),
                  ),
                ],
              ),
              if (chat.phoneDigits.isNotEmpty) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: '+${chat.phoneDigits}'),
                      );
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Number copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy number'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        scrolledUnderElevation: 0,
        shape: Border(
          bottom: BorderSide(color: theme.dividerTheme.color ?? Colors.black12),
        ),
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _showInfo,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Hero(
                  tag: 'avatar_${chat.remoteJid}',
                  child: ChatAvatar(
                    name: chat.displayName,
                    imageUrl: chat.profilePicUrl,
                    isGroup: chat.isGroup,
                    size: 40,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chat.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      Text(
                        chat.isGroup
                            ? 'Group · tap for info'
                            : (chat.phoneDigits.isNotEmpty &&
                                      chat.displayName != '+${chat.phoneDigits}'
                                  ? '+${chat.phoneDigits}'
                                  : 'Tap for info'),
                        maxLines: 1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Chat info',
            onPressed: _showInfo,
            icon: const Icon(Icons.info_outline_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: AnimatedScale(
        scale: _showJump ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 56),
          child: FloatingActionButton.small(
            heroTag: null,
            backgroundColor: isDark
                ? AppColors.darkSurfaceVariant
                : Colors.white,
            foregroundColor: theme.colorScheme.primary,
            onPressed: () => _scroll.animateTo(
              0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            ),
            child: const Icon(Icons.keyboard_double_arrow_down_rounded),
          ),
        ),
      ),
      body: ChatWallpaper(
        child: Column(
          children: [
            Expanded(child: _buildMessages(theme)),
            _ReadOnlyBar(isDark: isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(ThemeData theme) {
    if (_messages.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return EmptyState(
        icon: _error != null
            ? Icons.cloud_off_rounded
            : Icons.chat_bubble_outline_rounded,
        title: _error != null ? 'Could not load messages' : 'No messages yet',
        message: _error ?? 'No messages are stored for this chat.',
        action: _error == null
            ? null
            : FilledButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
      );
    }

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      itemCount: _messages.length + 1,
      itemBuilder: (context, i) {
        if (i == _messages.length) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : (_error != null
                        ? TextButton.icon(
                            onPressed: _loadMore,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Load older messages'),
                          )
                        : (_hasMore
                              ? const SizedBox.shrink()
                              : const _StartOfHistory())),
            ),
          );
        }
        // List is reversed: index 0 is the newest message.
        final msg = _messages[i];
        final older = i + 1 < _messages.length ? _messages[i + 1] : null;
        final newer = i > 0 ? _messages[i - 1] : null;

        bool sameDay(LiveMessage? a, LiveMessage b) =>
            a?.timestamp != null &&
            b.timestamp != null &&
            DateUtils.isSameDay(a!.timestamp, b.timestamp);
        bool sameRun(LiveMessage? a, LiveMessage b) =>
            a != null &&
            a.fromMe == b.fromMe &&
            a.senderName == b.senderName &&
            sameDay(a, b) &&
            (a.timestamp!.difference(b.timestamp!).inMinutes.abs() < 5);

        final showDay =
            msg.timestamp != null && (older == null || !sameDay(older, msg));
        final first = showDay || !sameRun(older, msg);
        final last = !sameRun(newer, msg);

        return Column(
          children: [
            if (showDay) DayDivider(date: msg.timestamp!),
            MessageBubble(
              text: msg.text,
              mine: msg.fromMe,
              time: msg.timestamp,
              senderName: widget.chat.isGroup && !msg.fromMe
                  ? msg.senderName
                  : null,
              status: bubbleStatusFrom(msg.status),
              isFirstInGroup: first,
              isLastInGroup: last,
            ),
          ],
        );
      },
    );
  }
}

class _ReadOnlyBar extends StatelessWidget {
  const _ReadOnlyBar({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: AppShadows.soft(theme.brightness),
        ),
        child: Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Read-only history. Send messages from Compose or Campaigns.',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartOfHistory extends StatelessWidget {
  const _StartOfHistory();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.warningBg.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.15 : 0.9,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.history_rounded,
            size: 15,
            color: AppColors.warningFg,
          ),
          const SizedBox(width: 6),
          Text(
            'Start of stored history',
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppColors.warningFg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoStat extends StatelessWidget {
  const _InfoStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
