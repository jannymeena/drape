import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// The top bar of every tab (`handoff/Shop_Tab`): the tab's name in large
/// serif on the left and its [actions] as plain icons on the right. The
/// bottom-bar twin of [DrapeBottomNav] — one look on every tab. (Profile is
/// its own tab, so no profile photo here.)
///
/// It scrolls with the content; put it first in the tab's list (or use
/// [TabTopBar.sliver] in a `CustomScrollView`).
class TabTopBar extends StatelessWidget {
  const TabTopBar({
    super.key,
    required this.title,
    this.label,
    this.actions = const [],
  });

  final String title;

  /// A small taupe small-caps label beside the title, on its baseline
  /// (Today's date). It gives way (ellipsis) before the title does.
  final String? label;

  /// Usually [TabTopBarAction]s.
  final List<Widget> actions;

  /// Bar height, padding included — the same on every tab so the title
  /// doesn't jump when switching.
  static const height = 64.0;

  /// The bar as a sliver; [pinned] keeps it on top while the list scrolls
  /// under it.
  static Widget sliver({
    Key? key,
    required String title,
    String? label,
    List<Widget> actions = const [],
    bool pinned = false,
  }) => SliverPersistentHeader(
    key: key,
    pinned: pinned,
    delegate: _SliverBar(
      TabTopBar(title: title, label: label, actions: actions),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    flex: label == null ? 1 : 0,
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                    ),
                  ),
                  if (label case final label?) ...[
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: context.colors.taupe,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.8,
                            ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// An icon on [TabTopBar]; [dot] puts a small red dot on it (unread).
class TabTopBarAction extends StatelessWidget {
  const TabTopBarAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dot = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool dot;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: dot,
      smallSize: 8,
      backgroundColor: context.colors.error,
      // Swapping icons (search ↔ close) turns and fades instead of snapping.
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (child, a) => RotationTransition(
          turns: Tween(begin: 0.75, end: 1.0).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
        child: Icon(icon, key: ValueKey(icon), color: context.colors.inkSoft),
      ),
    ),
  );
}

class _SliverBar extends SliverPersistentHeaderDelegate {
  _SliverBar(this.bar);

  final TabTopBar bar;

  @override
  double get minExtent => TabTopBar.height;

  @override
  double get maxExtent => TabTopBar.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ColoredBox(color: context.colors.ivory, child: bar);

  @override
  bool shouldRebuild(_SliverBar old) => true;
}
