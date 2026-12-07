import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';

/// Shades of the brand green, picked per name so avatars stay on-theme but
/// are still easy to tell apart.
const _avatarTones = <Color>[
  Color(0xFF0E6F5C),
  Color(0xFF13806B),
  Color(0xFF0A5547),
  Color(0xFF2E8B74),
  Color(0xFF3F7F6E),
  Color(0xFF1F6B5A),
];

String chatInitials(String name) {
  final words = name
      .replaceAll(RegExp(r'[^A-Za-z0-9 ]'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  if (words.first.startsWith(RegExp(r'\d'))) return '';
  final first = words.first[0];
  final second = words.length > 1 ? words[1][0] : '';
  return (first + second).toUpperCase();
}

/// Round avatar: profile photo when available, otherwise initials on a
/// green gradient.
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.isGroup = false,
    this.size = 52,
  });

  final String name;
  final String? imageUrl;
  final bool isGroup;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = _avatarTones[name.hashCode.abs() % _avatarTones.length];
    final initials = chatInitials(name);
    final fallback = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(tone, Colors.white, 0.18)!, tone],
        ),
      ),
      alignment: Alignment.center,
      child: isGroup || initials.isEmpty
          ? Icon(
              isGroup ? Icons.groups_rounded : Icons.person_rounded,
              color: Colors.white,
              size: size * 0.5,
            )
          : Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: size * 0.34,
                letterSpacing: 0.5,
              ),
            ),
    );

    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: imageUrl == null
            ? fallback
            : Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
      ),
    );
  }
}

/// Subtle dotted wallpaper behind messages.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? const Color(0xFF0D1311) : const Color(0xFFEFEBE3),
      child: CustomPaint(
        painter: _DotsPainter(
          color: (isDark ? Colors.white : AppColors.primary).withValues(
            alpha: isDark ? 0.035 : 0.06,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const gap = 22.0;
    for (var y = 0.0; y < size.height; y += gap) {
      final offset = (y ~/ gap).isEven ? 0.0 : gap / 2;
      for (var x = offset; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.3, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

String dayLabel(DateTime d) {
  final now = DateTime.now();
  if (DateUtils.isSameDay(d, now)) return 'Today';
  if (DateUtils.isSameDay(d, now.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  if (now.difference(d).inDays < 7) return DateFormat.EEEE().format(d);
  return DateFormat('d MMMM yyyy').format(d);
}

/// Centered pill with "Today", "Yesterday" or a date.
class DayDivider extends StatelessWidget {
  const DayDivider({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkSurfaceVariant
              : Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(10),
          boxShadow: AppShadows.soft(theme.brightness),
        ),
        child: Text(
          dayLabel(date),
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Delivery status shown on outgoing bubbles.
enum BubbleStatus { none, pending, sent, delivered, read }

BubbleStatus bubbleStatusFrom(String? raw) => switch (raw) {
  'READ' || 'PLAYED' => BubbleStatus.read,
  'DELIVERY_ACK' => BubbleStatus.delivered,
  'SERVER_ACK' => BubbleStatus.sent,
  'PENDING' => BubbleStatus.pending,
  _ => BubbleStatus.none,
};

/// A chat bubble. Outgoing bubbles use the brand gradient; incoming ones
/// are white cards. [isLastInGroup] draws the tail and extra spacing.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.text,
    required this.mine,
    this.time,
    this.senderName,
    this.status = BubbleStatus.none,
    this.isFirstInGroup = true,
    this.isLastInGroup = true,
    this.highlight,
  });

  final String text;
  final bool mine;
  final DateTime? time;
  final String? senderName;
  final BubbleStatus status;
  final bool isFirstInGroup;
  final bool isLastInGroup;

  /// Search term to highlight inside [text].
  final String? highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = mine ? Colors.white : theme.colorScheme.onSurface;
    final meta = mine
        ? Colors.white.withValues(alpha: 0.75)
        : theme.colorScheme.onSurfaceVariant;
    const r = Radius.circular(18);
    const small = Radius.circular(6);

    final radius = BorderRadius.only(
      topLeft: !mine && !isFirstInGroup ? small : r,
      topRight: mine && !isFirstInGroup ? small : r,
      bottomLeft: !mine && isLastInGroup
          ? const Radius.circular(4)
          : (mine ? r : small),
      bottomRight: mine && isLastInGroup
          ? const Radius.circular(4)
          : (mine ? small : r),
    );

    final statusIcon = switch (status) {
      BubbleStatus.read || BubbleStatus.delivered => Icons.done_all_rounded,
      BubbleStatus.sent => Icons.done_rounded,
      BubbleStatus.pending => Icons.schedule_rounded,
      BubbleStatus.none => null,
    };

    return Padding(
      padding: EdgeInsets.only(
        top: isFirstInGroup ? 6 : 1.5,
        bottom: isLastInGroup ? 4 : 1.5,
        left: mine ? 52 : 0,
        right: mine ? 0 : 52,
      ),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 8, 11, 7),
          decoration: BoxDecoration(
            gradient: mine ? AppColors.heroGradient : null,
            color: mine
                ? null
                : (isDark ? AppColors.darkSurfaceVariant : Colors.white),
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (senderName != null &&
                  senderName!.isNotEmpty &&
                  isFirstInGroup)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    senderName!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: mine
                          ? Colors.white
                          : _avatarTones[senderName.hashCode.abs() %
                                _avatarTones.length],
                    ),
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                children: [
                  _HighlightedText(
                    text: text,
                    query: highlight,
                    style: TextStyle(color: fg, fontSize: 15, height: 1.35),
                    highlightColor: mine
                        ? Colors.white.withValues(alpha: 0.35)
                        : AppColors.warningBg,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (time != null)
                          Text(
                            DateFormat('h:mm a').format(time!),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: meta,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        if (mine && statusIcon != null) ...[
                          const SizedBox(width: 3),
                          Icon(
                            statusIcon,
                            size: 15,
                            color: status == BubbleStatus.read
                                ? const Color(0xFF9BE7FF)
                                : meta,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.style,
    required this.highlightColor,
    this.query,
  });

  final String text;
  final String? query;
  final TextStyle style;
  final Color highlightColor;

  @override
  Widget build(BuildContext context) {
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return Text(text, style: style);
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final i = lower.indexOf(q, start);
      if (i < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (i > start) spans.add(TextSpan(text: text.substring(start, i)));
      spans.add(
        TextSpan(
          text: text.substring(i, i + q.length),
          style: TextStyle(
            backgroundColor: highlightColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = i + q.length;
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

/// Pill-style segmented tab bar for use inside an AppBar's `bottom`.
class PillTabBar extends StatelessWidget implements PreferredSizeWidget {
  const PillTabBar({super.key, required this.tabs});

  final List<({IconData icon, String label})> tabs;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Container(
        height: 46,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkSurfaceVariant
              : AppColors.lightSurfaceVariant,
          borderRadius: BorderRadius.circular(16),
        ),
        child: TabBar(
          dividerColor: Colors.transparent,
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          labelColor: Colors.white,
          unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          splashBorderRadius: BorderRadius.circular(12),
          tabs: [
            for (final t in tabs)
              Tab(
                height: 38,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(t.icon, size: 18),
                    const SizedBox(width: 6),
                    Text(t.label),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
