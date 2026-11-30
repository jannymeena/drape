import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../modules/profile/profile_hub_service.dart';
import '../../modules/profile/screens/profile_hub_screen.dart'
    show ProfileAvatar, ProfileHubScreen;
import '../theme/app_colors.dart';

/// The top bar of every tab (`handoff/Shop_Tab`): the tab's name in large
/// serif on the left, its [actions] as plain icons, and the user's photo on
/// the right (tapping it opens Profile). The bottom-bar twin of
/// [DrapeBottomNav] — one look on every tab.
///
/// It scrolls with the content; put it first in the tab's list (or use
/// [TabTopBar.sliver] in a `CustomScrollView`).
class TabTopBar extends ConsumerWidget {
  const TabTopBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.showAvatar = true,
  });

  final String title;

  /// Usually [TabTopBarAction]s.
  final List<Widget> actions;

  /// Off on the Profile tab itself.
  final bool showAvatar;

  /// Bar height, padding included — the same on every tab so the title
  /// doesn't jump when switching.
  static const height = 64.0;

  /// The bar as a sliver; [pinned] keeps it on top while the list scrolls
  /// under it.
  static Widget sliver({
    Key? key,
    required String title,
    List<Widget> actions = const [],
    bool showAvatar = true,
    bool pinned = false,
  }) => SliverPersistentHeader(
    key: key,
    pinned: pinned,
    delegate: _SliverBar(
      TabTopBar(title: title, actions: actions, showAvatar: showAvatar),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hub = showAvatar ? ref.watch(profileHubProvider).valueOrNull : null;
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
        child: Row(
          children: [
            Expanded(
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
            ...actions,
            if (showAvatar)
              Semantics(
                button: true,
                label: 'Profile',
                child: GestureDetector(
                  onTap: () => context.goNamed(ProfileHubScreen.name),
                  child: ProfileAvatar(
                    url: hub?.account.avatarUrl,
                    name: hub?.account.displayName ?? '',
                    size: 34,
                  ),
                ),
              ),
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
      backgroundColor: AppColors.error,
      // Swapping icons (search ↔ close) turns and fades instead of snapping.
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (child, a) => RotationTransition(
          turns: Tween(begin: 0.75, end: 1.0).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
        child: Icon(icon, key: ValueKey(icon), color: AppColors.inkSoft),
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
      ColoredBox(color: AppColors.ivory, child: bar);

  @override
  bool shouldRebuild(_SliverBar old) => true;
}
