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

/// A row with a full-width segmented picker under its title (Theme).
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

  /// Saves the choice; false slides the picker back.
  final Future<bool> Function(String value) onSelected;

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
          HubSlidingSegments(
            options: options,
            selected: selected,
            onSelected: onSelected,
            height: 40,
            inset: 4,
            radius: 12,
          ),
        ],
      ),
    );
  }
}

/// A compact two-way picker at the end of a row (Units: in / cm).
class HubMiniToggle extends StatelessWidget {
  const HubMiniToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(String, String)> options;
  final String selected;

  /// Saves the choice; false slides the picker back.
  final Future<bool> Function(String value) onSelected;

  @override
  Widget build(BuildContext context) => HubSlidingSegments(
    options: options,
    selected: selected,
    onSelected: onSelected,
    segmentWidth: 46,
    height: 32,
    inset: 3,
    radius: 10,
  );
}

/// The segmented picker behind [HubSegmentedRow] and [HubMiniToggle]: one
/// white thumb that slides to the picked option while the labels cross-fade
/// — instead of the old per-option snap. It moves on tap, before the save
/// returns; [onSelected] answering false (the save failed) slides it back.
class HubSlidingSegments extends StatefulWidget {
  const HubSlidingSegments({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.height,
    required this.inset,
    required this.radius,
    this.segmentWidth,
  });

  final List<(String, String)> options;
  final String selected;
  final Future<bool> Function(String value) onSelected;
  final double height;

  /// Track padding around the thumb.
  final double inset;
  final double radius;

  /// Fixed width per option; null shares the available width equally.
  final double? segmentWidth;

  static const duration = Duration(milliseconds: 260);

  @override
  State<HubSlidingSegments> createState() => _HubSlidingSegmentsState();
}

class _HubSlidingSegmentsState extends State<HubSlidingSegments> {
  late String _value = widget.selected;

  @override
  void didUpdateWidget(HubSlidingSegments old) {
    super.didUpdateWidget(old);
    // The saved value is the truth once it arrives.
    if (widget.selected != old.selected) _value = widget.selected;
  }

  Future<void> _pick(String value) async {
    if (value == _value) return;
    final before = _value;
    setState(() => _value = value);
    final saved = await widget.onSelected(value);
    if (!saved && mounted && _value == value) {
      setState(() => _value = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final index = options.indexWhere((o) => o.$1 == _value);
    final inner = widget.radius - widget.inset + 1;

    Widget track(double segment) => Container(
      height: widget.height,
      padding: EdgeInsets.all(widget.inset),
      decoration: BoxDecoration(
        color: AppColors.ivoryDim,
        borderRadius: BorderRadius.circular(widget.radius),
      ),
      child: Stack(
        children: [
          if (index >= 0)
            AnimatedPositioned(
              duration: HubSlidingSegments.duration,
              curve: Curves.easeOutCubic,
              left: index * segment,
              top: 0,
              bottom: 0,
              width: segment,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(inner),
                  boxShadow: const [
                    BoxShadow(color: Color(0x14512F1B), blurRadius: 4),
                  ],
                ),
              ),
            ),
          Row(
            children: [
              for (final (value, label) in options)
                SizedBox(
                  width: segment,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _pick(value),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: HubSlidingSegments.duration,
                        curve: Curves.easeOutCubic,
                        style: HubText.title(context).copyWith(
                          fontSize: 12,
                          color: value == _value
                              ? AppColors.ink
                              : AppColors.inkSoft,
                        ),
                        child: Text(label),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    final fixed = widget.segmentWidth;
    if (fixed != null) {
      return SizedBox(
        width: fixed * options.length + widget.inset * 2,
        child: track(fixed),
      );
    }
    return LayoutBuilder(
      builder: (context, c) =>
          track((c.maxWidth - widget.inset * 2) / options.length),
    );
  }
}
