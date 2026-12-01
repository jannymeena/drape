import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';

enum CapacityLevel { soft, urgent, blocked }

/// Wardrobe capacity warning — shown above the grid when usage trends near
/// the cap (22+ soft, 27+ urgent, 30 hard block).
class CapacityWarningBanner extends StatelessWidget {
  final int used;
  final int total;
  final CapacityLevel level;
  final VoidCallback? onUpgrade;
  final VoidCallback? onDismiss;

  const CapacityWarningBanner({
    super.key,
    required this.used,
    required this.total,
    required this.level,
    this.onUpgrade,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _palette(context.colors, level);
    final remaining = total - used;

    final headline = switch (level) {
      CapacityLevel.soft => '$used of $total items used. You have $remaining slots left.',
      CapacityLevel.urgent =>
        '$used of $total items used. Only $remaining slots left.',
      CapacityLevel.blocked => 'Wardrobe limit reached ($used/$total items)',
    };

    final cta = level == CapacityLevel.blocked
        ? 'View Premium Plans'
        : 'Upgrade to Pro for unlimited items →';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(palette.icon, color: palette.accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  headline,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.text,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              if (onDismiss != null)
                GestureDetector(
                  onTap: onDismiss,
                  child:
                      Icon(Icons.close, color: palette.accent, size: 16),
                ),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: onUpgrade,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: palette.cta,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                cta,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: context.colors.onAccent,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  _Palette _palette(AppPalette c, CapacityLevel l) {
    switch (l) {
      case CapacityLevel.soft:
        return _Palette(
          background: c.cream,
          border: c.goldDeep.withValues(alpha: 0.3),
          accent: c.goldDeep,
          text: c.isDark ? c.goldDark : const Color(0xFF7D5A11),
          cta: c.gold,
          icon: Icons.warning_amber_rounded,
        );
      case CapacityLevel.urgent:
        return _Palette(
          background: c.isDark
              ? const Color(0xFF2E1D10)
              : const Color(0xFFFDECDC),
          border: const Color(0x66B8631C),
          accent: c.isDark ? const Color(0xFFE08A45) : const Color(0xFFB8631C),
          text: c.isDark ? const Color(0xFFF2C29A) : const Color(0xFF6E380C),
          cta: c.gold,
          icon: Icons.warning_amber_rounded,
        );
      case CapacityLevel.blocked:
        return _Palette(
          background: c.errorContainer,
          border: c.error.withValues(alpha: 0.4),
          accent: c.error,
          text: c.onErrorContainer,
          cta: c.espresso,
          icon: Icons.block,
        );
    }
  }
}

class _Palette {
  final Color background;
  final Color border;
  final Color accent;
  final Color text;
  final Color cta;
  final IconData icon;

  const _Palette({
    required this.background,
    required this.border,
    required this.accent,
    required this.text,
    required this.cta,
    required this.icon,
  });
}
