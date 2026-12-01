import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../onboarding_controller.dart';
import '../screens/blueprint_aesthetics_screen.dart';
import '../screens/blueprint_fit_screen.dart';
import '../widgets/blueprint_scaffold.dart';
import 'shape_finder_controller.dart';
import '../widgets/pipeda_note.dart';
import '../widgets/step_swipe.dart';

// ─── Leaving the sub-flow ───────────────────────────────────────────────────

/// Back to step 2's shape grid, closing every sub-flow screen above it.
void backToShapeGrid(BuildContext context) {
  Navigator.of(context).popUntil(
    (route) => route.settings.name == BlueprintFitScreen.name || route.isFirst,
  );
}

/// Saves step 2 with [shape] (null = "Not sure") and the fit answers carried
/// from it, then carries on with the main flow at step 3. The save runs in the
/// background like every step's (see OnboardingController).
void finishShapeFinder(BuildContext context, WidgetRef ref, String? shape) {
  final finder = ref.read(shapeFinderProvider);
  ref
      .read(onboardingControllerProvider.notifier)
      .setBlueprintFit(
        bodyShape: shape,
        fitTops: finder.fitTops,
        fitBottoms: finder.fitBottoms,
      );
  context.goNamed(BlueprintAestheticsScreen.name);
}

// ─── Chrome ─────────────────────────────────────────────────────────────────

/// The sub-flow's page, laid out the same on every screen: the Blueprint
/// header (back button, centred [section] label, "Step 2 of 8" pill) and the
/// step 2 progress line; a scrolling body that opens with a
/// [ShapeFinderHeading] and ends with the screen's skip/change link, if any;
/// and a pinned bar with the screen's buttons ([bottom]) over the privacy
/// line.
class ShapeFinderScaffold extends StatelessWidget {
  const ShapeFinderScaffold({
    super.key,
    required this.section,
    required this.children,
    this.bottom,
    this.centeredFooter,
    this.onBack,
    this.onForward,
  });

  final String section;
  final List<Widget> children;
  final Widget? bottom;

  /// The page's closing link, centred in whatever space the body leaves
  /// (it simply follows the body once the page scrolls).
  final Widget? centeredFooter;

  /// Defaults to popping this screen.
  final VoidCallback? onBack;

  /// What a swipe left does: the screen's main button, while it's enabled.
  /// Null (e.g. answers still missing) switches the forward swipe off.
  final VoidCallback? onForward;

  @override
  Widget build(BuildContext context) {
    final caption = BlueprintText.caption(context);
    // Dark status-bar icons, set explicitly: coming back from the dark avatar
    // reveal would otherwise leave them light on this light page.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: context.colors.ivory,
        // Swipe right to go back, like the back button; left to go on, like
        // the main button.
        body: StepSwipe(
          onBack: onBack ?? () => Navigator.of(context).maybePop(),
          onForward: onForward,
          child: SafeArea(
            child: Column(
              children: [
                // A Hero, so the overline and progress line hold still while
                // the page slides between the sub-flow's screens.
                Hero(
                  tag: 'shape-finder-header',
                  flightShuttleBuilder: _pinnedHeaderFlight,
                  // Laid out like the Blueprint steps' header: back on the
                  // left, the step pill on the right, the section centred.
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: IconButton(
                                  onPressed:
                                      onBack ??
                                      () => Navigator.of(context).maybePop(),
                                  icon: const Icon(
                                    Icons.chevron_left,
                                    size: 28,
                                  ),
                                  color: context.colors.ink,
                                  tooltip: 'Go back',
                                ),
                              ),
                            ),
                            Text(
                              section.toUpperCase(),
                              textAlign: TextAlign.center,
                              style: caption.copyWith(
                                fontSize: 11,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: BlueprintStepPill(step: 2),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Padding(
                          padding: EdgeInsets.only(left: 12),
                          child: BlueprintProgressLine(
                            value: 2 / kBlueprintSteps,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          20,
                          20,
                          centeredFooter == null ? 24 : 8,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: children,
                          ),
                        ),
                      ),
                      if (centeredFooter case final footer?)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                            child: Center(child: footer),
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  decoration: BoxDecoration(
                    color: context.colors.ivory,
                    border: Border(top: BorderSide(color: context.colors.sand)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (bottom case final bottom?) ...[
                        bottom,
                        const SizedBox(height: 8),
                      ],
                      const PipedaNote(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The header's stand-in while a sub-flow screen slides: the destination's
/// header on the page colour, top-aligned and clipped.
Widget _pinnedHeaderFlight(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  return Material(
    color: toHeroContext.colors.ivory,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: (toHeroContext.widget as Hero).child,
      ),
    ),
  );
}

/// A big serif heading with an optional line under it.
class ShapeFinderHeading extends StatelessWidget {
  const ShapeFinderHeading(
    this.title, {
    super.key,
    this.body,
    this.center = false,
  });

  final String title;
  final String? body;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final align = center ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          textAlign: align,
          style: BlueprintText.heading(
            context,
          ).copyWith(color: context.colors.espressoDark),
        ),
        if (body != null) ...[
          const SizedBox(height: 8),
          Text(
            body!,
            textAlign: align,
            style: BlueprintText.subtitle(
              context,
            ).copyWith(fontSize: 14, height: 1.45),
          ),
        ],
      ],
    );
  }
}

/// The espresso call to action.
class ShapeFinderPrimaryButton extends StatelessWidget {
  const ShapeFinderPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.trailing,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leading;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return SizedBox(
      height: 56,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: enabled
              ? LinearGradient(
                  colors: [context.colors.espressoDark, context.colors.espresso],
                )
              : null,
          color: enabled ? null : context.colors.taupeSoft,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(14),
            child: _ButtonLabel(
              label: label,
              leading: leading,
              trailing: trailing,
              color: context.colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// The quieter alternative to [ShapeFinderPrimaryButton].
class ShapeFinderSecondaryButton extends StatelessWidget {
  const ShapeFinderSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Material(
        color: context.colors.ivoryWarm,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: _ButtonLabel(
            label: label,
            leading: leading,
            color: onPressed == null ? context.colors.taupe : context.colors.espressoDark,
          ),
        ),
      ),
    );
  }
}

class _ButtonLabel extends StatelessWidget {
  const _ButtonLabel({
    required this.label,
    required this.color,
    this.leading,
    this.trailing,
  });

  final String label;
  final Color color;
  final IconData? leading;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (leading != null) ...[
          Icon(leading, size: 20, color: color),
          const SizedBox(width: 10),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium!.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Icon(trailing, size: 20, color: color),
        ],
      ],
    );
  }
}

/// A text link with an optional icon either side.
class ShapeFinderLink extends StatelessWidget {
  const ShapeFinderLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.trailing,
    this.underline = false,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? leading;
  final IconData? trailing;
  final bool underline;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(foregroundColor: context.colors.espressoDark),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[
              Icon(leading, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: BlueprintText.option(context).copyWith(
                  fontSize: 14,
                  color: context.colors.espressoDark,
                  decoration: underline ? TextDecoration.underline : null,
                  decorationColor: context.colors.espressoDark,
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 4),
              Icon(trailing, size: 18),
            ],
          ],
        ),
      ),
    );
  }
}

/// A white card on the soft shadow the sub-flow uses throughout.
class ShapeFinderCard extends StatelessWidget {
  const ShapeFinderCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.shadow = true,
    this.radius = 20,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final bool shadow;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.colors.white;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow
            ? const [
                BoxShadow(
                  color: Color(0x0F2A1810),
                  blurRadius: 24,
                  spreadRadius: -4,
                  offset: Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// An icon in a tinted circle.
class ShapeFinderBadgeIcon extends StatelessWidget {
  const ShapeFinderBadgeIcon(
    this.icon, {
    super.key,
    this.size = 36,
    this.background,
    this.color,
  });

  final IconData icon;
  final double size;
  final Color? background;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.colors.sage;
    final background = this.background ?? context.colors.sageDim;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.5, color: color),
    );
  }
}
