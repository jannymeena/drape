import 'package:flutter/material.dart';

/// Shows [child] when [visible] by sliding it down from under whatever sits
/// above it (and fading in), and slides it back up when hidden — the
/// search bars on Shop and Wardrobe.
class SlideDownReveal extends StatelessWidget {
  const SlideDownReveal({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, a) => SizeTransition(
      sizeFactor: a,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.3),
            end: Offset.zero,
          ).animate(a),
          child: child,
        ),
      ),
    ),
    child: visible
        ? KeyedSubtree(key: const ValueKey('shown'), child: child)
        : const SizedBox(key: ValueKey('hidden'), width: double.infinity),
  );
}
