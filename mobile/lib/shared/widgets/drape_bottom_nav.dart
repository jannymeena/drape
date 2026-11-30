import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Order = the shell's branch order in `router_provider.dart`.
enum DrapeNavDestination { today, wardrobe, stylist, shop, profile }

/// The app's tab bar (`handoff/Shop_Tab/shop_curated_deals`): a white bar
/// with a soft shadow, sentence-case labels, and a pill behind the active
/// tab's icon.
class DrapeBottomNav extends StatelessWidget {
  final DrapeNavDestination current;
  final ValueChanged<DrapeNavDestination> onSelected;

  const DrapeBottomNav({
    super.key,
    required this.current,
    required this.onSelected,
  });

  static const _items = [
    (DrapeNavDestination.today, 'Today', Icons.roofing_outlined),
    (DrapeNavDestination.wardrobe, 'Wardrobe', Icons.checkroom_outlined),
    (DrapeNavDestination.stylist, 'Stylist', Icons.auto_awesome_outlined),
    (DrapeNavDestination.shop, 'Shop', Icons.shopping_bag_outlined),
    (DrapeNavDestination.profile, 'Profile', Icons.account_circle_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.white,
        boxShadow: [
          BoxShadow(
            color: AppColors.espressoDark.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 72,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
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
        ),
      ),
    );
  }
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

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.espressoDark : AppColors.inkSoft;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 52,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? AppColors.sand : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontSize: 11,
                  letterSpacing: 0,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
