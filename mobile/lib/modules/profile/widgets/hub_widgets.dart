import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';

/// Building blocks of the profile hub (`handoff/Profile_Settings/
/// profile_settings_hub_zoura`): uppercase section titles, white grouped
/// cards with 64dp rows (tinted icon tile, 13sp title, 11sp subtitle) and
/// hairlines inset past the icon, switches and segmented controls.
class HubText {
  HubText._();

  static TextStyle title(BuildContext c) =>
      Theme.of(c).textTheme.bodyMedium!.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
        height: 1.3,
      );

  static TextStyle subtitle(BuildContext c) => Theme.of(c).textTheme.bodySmall!
      .copyWith(fontSize: 11, color: AppColors.inkSoft, height: 1.35);

  static TextStyle sectionLabel(BuildContext c) =>
      Theme.of(c).textTheme.labelSmall!.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: AppColors.inkSoft,
      );
}

const _cardShadow = [
  BoxShadow(color: Color(0x08512F1B), blurRadius: 4, offset: Offset(0, 1)),
];

/// A titled group of rows. [badge] is the small pill beside the title ("Used
/// by your stylist"); [footer] sits under the card.
class HubSection extends StatelessWidget {
  const HubSection({
    super.key,
    required this.title,
    required this.children,
    this.badge,
    this.footer,
  });

  final String title;
  final String? badge;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: HubText.sectionLabel(context),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.ivoryDim,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: HubText.subtitle(
                      context,
                    ).copyWith(fontSize: 10, fontWeight: FontWeight.w500),
                  ),
                ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: _cardShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Container(
                      height: 1,
                      margin: const EdgeInsets.only(left: 68),
                      color: AppColors.sand.withValues(alpha: 0.6),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        ?footer,
      ],
    );
  }
}

/// The 36dp rounded icon tile at the start of a row.
class HubIconTile extends StatelessWidget {
  const HubIconTile(this.icon, {super.key, this.danger = false});

  final IconData icon;
  final bool danger;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: danger ? AppColors.errorContainer : AppColors.sand,
      borderRadius: BorderRadius.circular(10),
    ),
    alignment: Alignment.center,
    child: Icon(
      icon,
      size: 20,
      color: danger ? AppColors.error : AppColors.espressoDark,
    ),
  );
}

/// A 64dp hub row. Tappable rows end in a chevron unless [trailing] says
/// otherwise; [searchText] is what the hub's search matches (defaults to
/// title + subtitle).
class HubRow extends StatelessWidget {
  const HubRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;

  String get searchText => '$title ${subtitle ?? ''}';

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                HubIconTile(icon, danger: danger),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HubText.title(context).copyWith(
                          color: danger ? AppColors.error : AppColors.ink,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HubText.subtitle(context),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                trailing ??
                    (onTap != null
                        ? const Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: AppColors.inkSoft,
                          )
                        : const SizedBox.shrink()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The hub's switch: 48×24, espresso when on, sand when off.
class HubSwitch extends StatelessWidget {
  const HubSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      button: true,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 48,
          height: 24,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value ? AppColors.espressoDark : AppColors.sand,
            borderRadius: BorderRadius.circular(999),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 160),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: AppColors.ivory,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 2)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The hub's pill: Free / Unlock Pro / Up to date.
class HubPill extends StatelessWidget {
  const HubPill(this.label, {super.key, this.positive = false, this.onTap});

  final String label;
  final bool positive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: positive ? AppColors.sageDim : AppColors.sand,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: HubText.subtitle(context).copyWith(
          fontWeight: FontWeight.w600,
          color: positive ? AppColors.sage : AppColors.espressoDark,
        ),
      ),
    );
    return onTap == null ? pill : GestureDetector(onTap: onTap, child: pill);
  }
}

/// A row with a segmented control under it (Theme: System / Light / Dark).
class HubSegmentedRow extends StatelessWidget {
  const HubSegmentedRow({
    super.key,
    required this.icon,
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final List<(String, String)> options; // (value, label)
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HubIconTile(icon),
              const SizedBox(width: 12),
              Text(title, style: HubText.title(context)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 40,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.ivoryDim,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                for (final (value, label) in options)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onSelected(value),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: value == selected
                              ? AppColors.white
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: value == selected
                              ? const [
                                  BoxShadow(
                                    color: Color(0x14512F1B),
                                    blurRadius: 4,
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          label,
                          style: HubText.title(context).copyWith(
                            fontSize: 12,
                            color: value == selected
                                ? AppColors.ink
                                : AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact two-option toggle at the end of a row (Units: in / cm).
class HubMiniToggle extends StatelessWidget {
  const HubMiniToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(String, String)> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.ivoryDim,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in options)
            GestureDetector(
              onTap: () => onSelected(value),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: value == selected
                      ? AppColors.white
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  label,
                  style: HubText.title(context).copyWith(
                    fontSize: 12,
                    color: value == selected
                        ? AppColors.ink
                        : AppColors.inkSoft,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
