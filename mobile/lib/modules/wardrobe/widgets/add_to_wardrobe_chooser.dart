import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';

enum AddToWardrobeChoice { upload, scan, manual }

/// The body of the "How would you like to add?" sheet — open it inside an
/// [AppBottomSheet] titled [AddToWardrobeChooser.title], which supplies the
/// grabber, title and scrolling.
class AddToWardrobeChooser extends StatelessWidget {
  static const title = 'How would you like to add?';

  /// Free-tier capacity. Both null → the capacity banner is hidden (SP1, where
  /// the tier-gated cap isn't sourced yet); SP2 wires real values.
  final int? used;
  final int? remaining;
  final ValueChanged<AddToWardrobeChoice> onChoice;
  final VoidCallback? onUpgrade;

  const AddToWardrobeChooser({
    super.key,
    this.used,
    this.remaining,
    required this.onChoice,
    this.onUpgrade,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'The more items you add, the better your daily outfits.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (used != null && remaining != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.colors.cream,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: context.colors.goldDeep.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline,
                    color: context.colors.goldDeep, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'You have $used items. Add $remaining more to reach your limit.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: context.colors.isDark
                                  ? context.colors.goldDark
                                  : const Color(0xFF7D5A11),
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: onUpgrade,
                        child: Text(
                          'Upgrade for unlimited storage',
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: context.colors.espresso,
                                    decoration: TextDecoration.underline,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        _ChoiceCard(
          icon: Icons.photo_library_outlined,
          title: 'Upload Photos',
          body:
              'Add multiple clothes at once from your camera roll. Fastest way to build your wardrobe.',
          accent: const _BestForBadge(),
          highlighted: true,
          onTap: () => onChoice(AddToWardrobeChoice.upload),
        ),
        const SizedBox(height: 12),
        _ChoiceCard(
          icon: Icons.qr_code_scanner_outlined,
          title: 'Scan New Item',
          body: 'Point your camera at any garment for instant AI tagging.',
          onTap: () => onChoice(AddToWardrobeChoice.scan),
        ),
        const SizedBox(height: 12),
        _ChoiceCard(
          icon: Icons.edit_outlined,
          title: 'Add Manually',
          body: 'Detail every stitch, fabric, and origin.',
          onTap: () => onChoice(AddToWardrobeChoice.manual),
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? accent;
  final bool highlighted;
  final VoidCallback onTap;

  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.accent,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: highlighted ? context.colors.espresso : context.colors.taupeSoft,
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.ivoryDim,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: context.colors.espresso, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(body,
                        style: Theme.of(context).textTheme.bodySmall),
                    if (accent != null) ...[
                      const SizedBox(height: 8),
                      accent!,
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.taupe),
            ],
          ),
        ),
      ),
    );
  }
}

class _BestForBadge extends StatelessWidget {
  const _BestForBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: context.colors.sage,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'BEST FOR 10+ ITEMS',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.colors.onAccent,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
