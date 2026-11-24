import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/titled_screen_header.dart';
import '../widgets/blueprint_chip.dart';
import '../widgets/blueprint_choice_card.dart';
import '../widgets/blueprint_scaffold.dart';
import 'seed_progress.dart';

/// Shared pieces of the Build My Wardrobe screens. They follow the Style
/// Blueprint's look so the last onboarding step reads as part of the same
/// flow: `BlueprintText`'s type scale (Newsreader 26 headings, 13sp body),
/// the back-chevron + pill header with a progress line, 12dp cards with a
/// fine warm border, `BlueprintChip` chips and the flat espresso button.

/// The seed screens' type scale — `BlueprintText`, plus the card sizes the
/// blueprint cards use (`BlueprintChoiceCard`, the reveal's snapshot).
class SeedText {
  SeedText._();

  /// Screen and sheet titles: the blueprint question heading (Newsreader 26).
  static TextStyle title(BuildContext context) =>
      BlueprintText.heading(context);

  /// A heading inside a card ("Almost there. Add 2 more tops.").
  static TextStyle cardTitle(BuildContext context) => BlueprintText.heading(
    context,
  ).copyWith(fontSize: 18, height: 1.3, letterSpacing: -0.3);

  /// The line under a title. 13sp.
  static TextStyle subtitle(BuildContext context) =>
      BlueprintText.subtitle(context);

  /// A card's or row's label: 14sp semibold (`BlueprintChoiceCard`).
  static TextStyle option(BuildContext context) => BlueprintText.optionSupport(
    context,
  ).copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink);

  /// The detail line under an option. 12sp.
  static TextStyle detail(BuildContext context) => BlueprintText.optionSupport(
    context,
  ).copyWith(fontSize: 12, height: 1.5, color: BlueprintChoiceCard.soft);

  /// Running copy. 13sp.
  static TextStyle body(BuildContext context) =>
      BlueprintText.optionSupport(context);

  /// Small labels: counts, pills, captions. 12sp medium.
  static TextStyle caption(BuildContext context) =>
      BlueprintText.caption(context);
}

/// Newsreader at [size] — numbers in rings and lists.
TextStyle seedSerif(
  double size, {
  FontWeight weight = FontWeight.w600,
  Color? color,
}) => GoogleFonts.newsreader(
  fontSize: size,
  fontWeight: weight,
  height: 1.15,
  letterSpacing: -0.02 * size,
  color: color ?? AppColors.ink,
);

/// The upper-case eyebrow ("CATEGORY", "IMPORTED WARDROBE (9)"), as the
/// blueprint reveal sets "YOUR PALETTE": 10sp semibold, tracked, taupe.
TextStyle seedLabel(BuildContext context, {Color? color}) =>
    BlueprintText.optionSupport(context).copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.5,
      color: color ?? AppColors.taupe,
    );

/// The reveal snapshot card's soft lift, for photos.
const seedShadow = [
  BoxShadow(color: Color(0x0F6B4530), blurRadius: 12, offset: Offset(0, 2)),
];

/// A blueprint card: white, 12dp corners, fine warm border.
BoxDecoration seedCard({Color color = AppColors.white}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(color: BlueprintChoiceCard.line),
);

/// A titled header: the app's pushed-screen header (`TitledScreenHeader` —
/// back arrow, centred Newsreader title), with the seed progress line under
/// it when [progress] is given.
class SeedTitledHeader extends StatelessWidget {
  const SeedTitledHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.progress,
  });

  final String title;
  final VoidCallback onBack;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TitledScreenHeader(title: title, onBack: onBack),
        if (progress case final p?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: BlueprintProgressLine(value: p.clamp(0, 1).toDouble()),
          ),
      ],
    );
  }
}

/// The blueprint step header: back chevron on the left, a pill on the right
/// ([pill], e.g. "Wardrobe seed"), and — with [progress] — the progress line
/// under them. [trailing] sits after the pill.
class SeedHeader extends StatelessWidget {
  const SeedHeader({
    super.key,
    required this.pill,
    this.progress,
    this.onBack,
    this.trailing,
    this.dark = false,
  });

  final String pill;
  final double? progress;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final canPop = onBack != null || Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 8, 16, progress == null ? 8 : 16),
      child: Column(
        children: [
          Row(
            children: [
              if (canPop)
                IconButton(
                  onPressed: onBack ?? () => Navigator.maybePop(context),
                  icon: const Icon(Icons.chevron_left, size: 28),
                  color: AppColors.ink,
                  tooltip: 'Go back',
                )
              else
                const SizedBox(width: 48, height: 48),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.ivoryHigh,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  pill,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.ink,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          if (progress case final p?) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: BlueprintProgressLine(value: p.clamp(0, 1).toDouble()),
            ),
          ],
        ],
      ),
    );
  }
}

/// The blueprint's sticky bottom bar: [above] (e.g. "Skip for now") and the
/// primary button, on ivory under a fine top rule. (No PIPEDA line here.)
class SeedBottomBar extends StatelessWidget {
  const SeedBottomBar({super.key, required this.button, this.above});

  final Widget button;
  final Widget? above;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.ivory,
        border: Border(top: BorderSide(color: AppColors.sand)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?above,
              if (above == null) const SizedBox(height: 8),
              button,
            ],
          ),
        ),
      ),
    );
  }
}

/// The blueprint's quiet "Skip for now" link: 12sp, muted.
class SeedSkipLink extends StatelessWidget {
  const SeedSkipLink({
    super.key,
    required this.onPressed,
    this.label = 'Skip for now',
  });

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.inkSoft.withValues(alpha: 0.75);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(foregroundColor: color),
      child: Text(
        label,
        style: BlueprintText.optionSupport(
          context,
        ).copyWith(fontSize: 12, fontWeight: FontWeight.w500, color: color),
      ),
    );
  }
}

/// The blueprint's primary button: flat espresso, 12dp corners, 56 tall;
/// taupe when disabled (null [onPressed]).
class SeedPrimaryButton extends StatelessWidget {
  const SeedPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.leadingIcon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? leadingIcon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: AppColors.white,
        fontWeight: FontWeight.w600,
      ),
    );
    return SizedBox(
      height: 56,
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.espresso,
          disabledBackgroundColor: busy
              ? AppColors.espresso
              : AppColors.taupeSoft,
          foregroundColor: AppColors.white,
          disabledForegroundColor: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(AppColors.white),
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leadingIcon != null) ...[
                    Icon(leadingIcon, size: 20, color: AppColors.white),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: text),
                  if (icon != null) ...[
                    const SizedBox(width: 8),
                    Icon(icon, size: 20, color: AppColors.white),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Circular progress ring with a centred label ("0/15 · ITEMS").
class SeedRing extends StatelessWidget {
  const SeedRing({
    super.key,
    required this.value,
    required this.size,
    required this.child,
    this.stroke = 6,
  });

  /// 0..1.
  final double value;
  final double size;
  final double stroke;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(value.clamp(0, 1).toDouble(), stroke),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.stroke);

  final double value;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..color = AppColors.sand
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (value <= 0) return;
    final arc = Paint()
      ..color = AppColors.espresso
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.stroke != stroke;
}

/// Category chips for the add/verify forms — `BlueprintChip`s. A category
/// outside the six (a scan filed under `bags`) is shown as an extra chip so
/// it isn't lost.
class SeedCategoryChips extends StatelessWidget {
  const SeedCategoryChips({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final options = [...seedFormCategories];
    final current = selected;
    if (current != null && !options.any((o) => o.$1 == current)) {
      options.add((current, seedCategoryLabel(current)));
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in options)
          BlueprintChip(
            label: label,
            selected: value == selected,
            onTap: () => onSelect(value),
          ),
      ],
    );
  }
}

/// One round colour swatch; selected = espresso ring + check.
class SeedSwatch extends StatelessWidget {
  const SeedSwatch({
    super.key,
    required this.colour,
    required this.selected,
    required this.onTap,
    this.size = 44,
  });

  final SeedColour colour;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final light = colour.color.computeLuminance() > 0.5;
    return Semantics(
      label: colour.label,
      selected: selected,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: size + 12,
          child: Center(
            child: Container(
              width: selected ? size + 8 : size,
              height: selected ? size + 8 : size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: AppColors.espresso, width: 2)
                    : null,
              ),
              padding: EdgeInsets.all(selected ? 3 : 0),
              child: Container(
                decoration: BoxDecoration(
                  color: colour.color,
                  shape: BoxShape.circle,
                  // A ghost ring so white reads on ivory.
                  border: Border.all(
                    color: AppColors.taupeSoft.withValues(
                      alpha: light ? 0.8 : 0,
                    ),
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: light ? AppColors.espresso : AppColors.white,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sheet grabber bar.
class SeedGrabber extends StatelessWidget {
  const SeedGrabber({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(top: 10, bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.sand,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

/// Opens a Build My Wardrobe bottom sheet: ivory, 28dp top corners, scrim.
Future<T?> showSeedSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.ivory,
    barrierColor: AppColors.espressoDeep.withValues(alpha: 0.45),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: builder,
  );
}

// ─── Garment icons ───────────────────────────────────────────────────

/// Line icons for the seed categories (Material Icons has no t-shirt,
/// trousers or dress): 24-unit SVG paths, stroked in [color].
class SeedGarmentIcon extends StatelessWidget {
  const SeedGarmentIcon(this.category, {super.key, this.size = 20, this.color});

  final String category;
  final double size;
  final Color? color;

  static const _paths = <String, String>{
    'tops':
        'M8.5 3.5 4 5.8 2.5 9.8 5.6 11 6.5 9.2V20.5h11V9.2l.9 1.8 3.1-1.2L20 5.8 15.5 3.5C15 5 13.7 6 12 6S9 5 8.5 3.5Z',
    'bottoms': 'M6.5 3.5h11l1 17h-4.6L12 10l-1.9 10.5H5.5l1-17ZM6.5 7h11',
    'shoes':
        'M3.5 6.5v11h17c0-2.4-1.2-3.6-3.4-4.2l-4.6-1.3c-1.7-.5-2.9-1.9-3.3-3.6l-.4-1.9H3.5ZM3.5 20h17',
    'outerwear':
        'M9 3.5 12 7l3-3.5 4 2 2 15h-5.5V12M9 3.5l-4 2-2 15h5.5V12M12 7v13.5M12 7l-3 5M12 7l3 5',
    'dresses': 'M9.5 3.5h5l-.8 5L18 20.5H6l4.3-12-.8-5ZM9.7 8.5h4.6',
    'accessories':
        'M7 9.5h10l1.5 11h-13L7 9.5ZM9.5 9.5V8a2.5 2.5 0 0 1 5 0v1.5',
  };

  @override
  Widget build(BuildContext context) {
    final d = _paths[category] ?? _paths['accessories']!;
    final c = color ?? AppColors.espresso;
    final hex = (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'fill="none" stroke="#$hex" stroke-width="1.6" stroke-linejoin="round" '
        'stroke-linecap="round"><path d="$d"/></svg>';
    return SvgPicture.string(svg, width: size, height: size);
  }
}

/// A 4dp bar on the blueprint progress line's track; sage once [done].
class SeedBar extends StatelessWidget {
  const SeedBar({super.key, required this.value, this.done = false});

  final double value;
  final bool done;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: LinearProgressIndicator(
      value: value.clamp(0, 1).toDouble(),
      minHeight: 4,
      backgroundColor: AppColors.sand,
      valueColor: AlwaysStoppedAnimation(
        done ? AppColors.sage : AppColors.espresso,
      ),
    ),
  );
}

/// A text field in the blueprint card look: white, 12dp corners, fine warm
/// border, espresso when focused (like a picked card); red with [error].
InputDecoration seedInput(
  BuildContext context, {
  String? hint,
  String? prefix,
  Widget? suffixIcon,
  bool error = false,
}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  final body = BlueprintText.option(context);
  return InputDecoration(
    hintText: hint,
    hintStyle: body.copyWith(
      fontWeight: FontWeight.w400,
      color: AppColors.taupe.withValues(alpha: 0.8),
    ),
    prefixText: prefix,
    prefixStyle: body.copyWith(color: AppColors.inkSoft),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: error
        ? AppColors.errorContainer.withValues(alpha: 0.35)
        : AppColors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
    border: border(error ? AppColors.error : BlueprintChoiceCard.line),
    enabledBorder: border(error ? AppColors.error : BlueprintChoiceCard.line),
    focusedBorder: border(error ? AppColors.error : AppColors.espresso, 1.5),
  );
}
