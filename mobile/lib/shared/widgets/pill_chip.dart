import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// The app's filter pill (Wardrobe categories, Shop filters): tan when off,
/// espresso with white text when on, fully rounded, 40 high. Optional
/// [leading] icon and [trailing] widget (a count, a remove ×).
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.leading,
    this.trailing,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final IconData? leading;
  final Widget? trailing;

  static const height = 40.0;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? context.colors.onAccent : context.colors.inkSoft;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? context.colors.espresso : context.colors.tanFixed,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  Icon(leading, size: 18, color: ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 6),
                  IconTheme(
                    data: IconThemeData(size: 16, color: ink),
                    child: trailing!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
