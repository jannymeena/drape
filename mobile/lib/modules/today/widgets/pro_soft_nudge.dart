import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';

/// Today's inline nudge once the week's outfit ideas are used up
/// (`handoff/Profile_Settings/zoura_inline_soft_nudge_feed_context`): what
/// Pro unlocks, when the free limit resets, and the way to Pro.
class ProSoftNudge extends StatelessWidget {
  const ProSoftNudge({
    super.key,
    required this.resetsAt,
    required this.onSeePro,
    required this.onExplore,
  });

  final DateTime resetsAt;
  final VoidCallback onSeePro;
  final VoidCallback onExplore;

  String _reset(BuildContext context) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final local = resetsAt.toLocal();
    final time = TimeOfDay.fromDateTime(local).format(context);
    return 'Free limit resets ${days[local.weekday - 1]} at $time.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.ivoryDim,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.goldSoft.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: context.colors.goldDark),
              const SizedBox(width: 8),
              Text(
                'ZOURA PRO',
                style: text.labelSmall?.copyWith(color: context.colors.goldDark, letterSpacing: 1.6),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'You’ve used this week’s outfit ideas.',
            style: text.titleMedium?.copyWith(color: context.colors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            'Pro unlocks unlimited styling, unlimited wardrobe items and a smarter stylist.',
            style: text.bodySmall?.copyWith(color: context.colors.inkSoft),
          ),
          const SizedBox(height: 6),
          Text(_reset(context), style: text.bodySmall?.copyWith(color: context.colors.taupe)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onSeePro,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.colors.espressoDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('See Pro'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: onExplore,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.colors.espressoDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Explore benefits'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
