import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum PillTone { success, warning, error, neutral, info }

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final PillTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      PillTone.success => (AppColors.successBg, AppColors.successFg),
      PillTone.warning => (AppColors.warningBg, AppColors.warningFg),
      PillTone.error => (AppColors.errorBg, AppColors.errorFg),
      PillTone.neutral => (AppColors.neutralBg, AppColors.neutralFg),
      PillTone.info => (
        AppColors.primaryContainer,
        AppColors.onPrimaryContainer,
      ),
    };

    final isDark = Theme.of(context).brightness == Brightness.dark;
    // In dark mode use a translucent tint of the foreground instead of the
    // light pastel background.
    final fill = isDark ? fg.withValues(alpha: 0.22) : bg;
    final textColor = isDark ? Color.lerp(fg, Colors.white, 0.55)! : fg;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withValues(alpha: isDark ? 0.35 : 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: textColor),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}
