import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_palette.dart';

/// The app bar of every screen opened from a tab (second, third, … level):
/// Flutter's [AppBar] with an espresso back arrow, the title bold and
/// left-aligned, flat on the ivory page. The top-level twin of
/// [DrapeBottomNav] / [TabTopBar] — one look on every pushed screen.
///
/// Put it in `Scaffold.appBar`; inside a page that already pads for the
/// status bar (a `SafeArea` column), pass `primary: false`.
class SubPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SubPageAppBar({
    super.key,
    required this.title,
    this.onBack,
    this.actions = const [],
    this.backIcon = Icons.arrow_back,
    this.primary = true,
  });

  final String title;

  /// Defaults to going back one screen.
  final VoidCallback? onBack;

  /// Icons on the right (share, menu, settings …).
  final List<Widget> actions;

  /// e.g. [Icons.close] for a flow that's dismissed rather than popped.
  final IconData backIcon;

  /// Whether it pads for the status bar itself.
  final bool primary;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      primary: primary,
      backgroundColor: context.colors.ivory,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 0,
      automaticallyImplyLeading: false,
      leading: IconButton(
        tooltip: backIcon == Icons.close ? 'Close' : 'Back',
        icon: Icon(backIcon, color: context.colors.espresso),
        onPressed:
            onBack ??
            () => context.canPop()
                ? context.pop()
                : Navigator.of(context).maybePop(),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: context.colors.ink,
          fontWeight: FontWeight.w700,
        ),
      ),
      actions: [...actions, if (actions.isNotEmpty) const SizedBox(width: 4)],
    );
  }
}
