import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// "Back to top" for a long tab (Wardrobe, Shop): a small floating button,
/// put in the tab's `Scaffold.floatingActionButton`, that fades in once
/// [controller]'s list is scrolled past [showAfter] and glides it back to
/// the top when tapped. Hidden (and untappable) near the top.
class ScrollToTopButton extends StatefulWidget {
  const ScrollToTopButton({
    super.key,
    required this.controller,
    this.showAfter = 600,
  });

  final ScrollController controller;

  /// Scroll offset (logical px) past which the button shows — about a
  /// screen down.
  final double showAfter;

  @override
  State<ScrollToTopButton> createState() => _ScrollToTopButtonState();
}

class _ScrollToTopButtonState extends State<ScrollToTopButton> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ScrollToTopButton old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final c = widget.controller;
    final visible = c.hasClients && c.offset > widget.showAfter;
    if (visible != _visible) setState(() => _visible = visible);
  }

  void _toTop() => widget.controller.animateTo(
    0,
    duration: const Duration(milliseconds: 450),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedScale(
        scale: _visible ? 1 : 0.6,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: FloatingActionButton.small(
            // Every tab may have one; no hero flight between them.
            heroTag: null,
            tooltip: 'Back to top',
            elevation: 2,
            backgroundColor: context.colors.espresso,
            foregroundColor: context.colors.onAccent,
            shape: const CircleBorder(),
            onPressed: _toTop,
            child: const Icon(Icons.arrow_upward, size: 20),
          ),
        ),
      ),
    );
  }
}
