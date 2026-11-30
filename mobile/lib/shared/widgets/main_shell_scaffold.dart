import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../modules/notifications/notifications_controller.dart';
import '../../modules/notifications/reminders.dart';
import '../../modules/profile/profile_hub_service.dart';
import '../../modules/shop/shop_browse_controller.dart';
import '../../modules/stylist/stylist_service.dart';
import '../../modules/wardrobe/wardrobe_controller.dart';
import '../theme/app_colors.dart';
import 'drape_bottom_nav.dart';

/// Hosts the five tab branches of the main app shell so each tab keeps its
/// own back stack and switching tabs doesn't reset scroll position.
///
/// `navigationShell` is supplied by `StatefulShellRoute.indexedStack`.
class MainShellScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainShellScaffold({super.key, required this.navigationShell});

  @override
  ConsumerState<MainShellScaffold> createState() => _MainShellScaffoldState();
}

class _MainShellScaffoldState extends ConsumerState<MainShellScaffold> {
  static const _destinations = DrapeNavDestination.values;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    // Profile was only fetched when its tab first opened, which flashed a
    // full-screen spinner on the first visit. Fetch it in the background
    // once the tabs are up (after the first frame, so the opening tab goes
    // first); the providers keep it, so the tab opens already filled in.
    // (The Shop loads on its first visit and keeps its own catalogue.)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(profileHubProvider);
      ref.read(profileMeasurementsProvider);
      // Keeps the phone's own reminders in step from here on.
      ref.read(reminderSyncProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _destinations[navigationShell.currentIndex];
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: navigationShell,
      bottomNavigationBar: DrapeBottomNav(
        current: current,
        onSelected: (dest) => _goBranch(_destinations.indexOf(dest)),
      ),
    );
  }

  @override
  void didUpdateWidget(MainShellScaffold old) {
    super.didUpdateWidget(old);
    // Back to a Shop, Wardrobe or Stylist already loaded (from the tab bar
    // or any link): show it as is and refresh it quietly.
    final now = navigationShell.currentIndex;
    if (now == old.navigationShell.currentIndex) return;
    switch (_destinations[now]) {
      case DrapeNavDestination.today when ref.exists(notificationsProvider):
        // The bell's dot: anything new since last time.
        ref.read(notificationsProvider.notifier).load();
      case DrapeNavDestination.shop when ref.exists(shopBrowseProvider):
        ref.read(shopBrowseProvider.notifier).refreshQuietly();
      case DrapeNavDestination.wardrobe
          when ref.exists(wardrobeControllerProvider):
        ref.read(wardrobeControllerProvider.notifier).refreshQuietly();
      case DrapeNavDestination.stylist when ref.exists(stylistHomeProvider):
        // Re-runs: the kept home stays up, swapped only if it changed.
        ref.invalidate(stylistHomeProvider);
      default:
    }
  }

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }
}

/// The tabs' bodies: every visited tab stays alive (scroll position, state)
/// but only the current one is on screen, and it fades in quickly on
/// switch instead of cutting — the hard cut is what made switching feel
/// abrupt. Hidden tabs are offstage with their tickers paused.
class FadeBranchContainer extends StatefulWidget {
  const FadeBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<FadeBranchContainer> createState() => _FadeBranchContainerState();
}

class _FadeBranchContainerState extends State<FadeBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _fade,
    curve: Curves.easeOut,
  );

  @override
  void didUpdateWidget(FadeBranchContainer old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.ivory,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            _branch(i, widget.children[i]),
        ],
      ),
    );
  }

  Widget _branch(int i, Widget child) {
    final active = i == widget.currentIndex;
    return Offstage(
      offstage: !active,
      child: TickerMode(
        enabled: active,
        // Same widget shape either way, so a tab's state survives switching.
        child: FadeTransition(
          opacity: active ? _opacity : kAlwaysCompleteAnimation,
          child: child,
        ),
      ),
    );
  }
}
