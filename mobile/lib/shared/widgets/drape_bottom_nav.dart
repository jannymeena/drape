import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_palette.dart';

/// Order = the shell's branch order in `router_provider.dart`.
enum DrapeNavDestination { today, wardrobe, stylist, shop, profile }

/// The app's tab bar (`handoff/Shop_Tab/shop_curated_deals`): a white bar
/// with a soft shadow, sentence-case labels, and a pill behind the active
/// tab's icon.
///
/// Below it, the phone's bottom inset. Android's (the gesture handle or the
/// button bar) is small and taken whole. iOS's home-indicator inset (34pt)
/// stacked whole under a 72pt bar made it far taller than a native tab bar
/// (49 + 34): there the bar is [iosHeight] and overlaps the inset, keeping
/// [iosInsetShare] of it — about what Apple's own tab bar leaves.
class DrapeBottomNav extends StatelessWidget {
  final DrapeNavDestination current;
  final ValueChanged<DrapeNavDestination> onSelected;

  const DrapeBottomNav({
    super.key,
    required this.current,
    required this.onSelected,
  });

  /// The bar's content height on Android and on iOS.
  static const height = 72.0;
  static const iosHeight = 64.0;

  /// How much of iOS's home-indicator inset stays under the bar.
  static const iosInsetShare = 0.6;

  static const _items = [
    (DrapeNavDestination.today, 'Today', Icons.roofing_outlined),
    (DrapeNavDestination.wardrobe, 'Wardrobe', Icons.checkroom_outlined),
    (DrapeNavDestination.stylist, 'Stylist', Icons.auto_awesome_outlined),
    (DrapeNavDestination.shop, 'Shop', Icons.shopping_bag_outlined),
    (DrapeNavDestination.profile, 'Profile', Icons.account_circle_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.white,
        boxShadow: [
          BoxShadow(
            color: context.colors.espressoDark.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: ios ? inset * iosInsetShare : inset),
        child: SizedBox(
          height: ios ? iosHeight : height,
          child: Stack(
            children: [
              // One pill that slides to the selected tab, behind the icons.
              AnimatedAlign(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment(
                  -1 + 2 * current.index / (_items.length - 1),
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / _items.length,
                  child: const _PillSlot(),
                ),
              ),
              Row(
                children: [
                  for (final (dest, label, icon) in _items)
                    _Item(
                      label: label,
                      icon: icon,
                      selected: current == dest,
                      onTap: () => onSelected(dest),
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

const _pillHeight = 30.0;
const _labelStyleSize = 11.0;

/// The sliding pill, laid out like an item (pill, gap, label line) so it
/// sits exactly behind the icon.
class _PillSlot extends StatelessWidget {
  const _PillSlot();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 52,
        height: _pillHeight,
        decoration: BoxDecoration(
          color: context.colors.sand,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
      const SizedBox(height: 3),
      Text(
        ' ',
        style: Theme.of(
          context,
        ).textTheme.labelSmall!.copyWith(fontSize: _labelStyleSize),
      ),
    ],
  );
}

class _Item extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _Item({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  static const _duration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.colors.espressoDark
        : context.colors.inkSoft;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        // No ripple: the pill sliding over is the feedback (a splash on
        // top of it read as flicker), plus a light haptic tick.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!selected) HapticFeedback.selectionClick();
            onTap();
          },
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: _pillHeight,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: color),
                  duration: _duration,
                  builder: (_, c, _) => Icon(icon, color: c, size: 22),
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: _duration,
                style: Theme.of(context).textTheme.labelSmall!.copyWith(
                  color: color,
                  fontSize: _labelStyleSize,
                  letterSpacing: 0,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                child: Text(label, maxLines: 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
