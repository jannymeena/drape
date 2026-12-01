import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../modules/notifications/notifications_controller.dart';
import '../../modules/notifications/reminders.dart';
import '../../modules/profile/profile_hub_service.dart';
import '../../modules/shop/shop_browse_controller.dart';
import '../../modules/stylist/stylist_service.dart';
import '../../modules/wardrobe/wardrobe_controller.dart';
import '../providers/theme_mode_provider.dart';
import '../theme/app_palette.dart';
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
    // The account's theme (Profile → Theme) wins once the profile loads.
    // Fresh data only: while the hub reloads (right after a settings save)
    // it still carries the old settings, and applying those flipped the
    // theme back and forth — a flicker on every switch.
    ref.listen(profileHubProvider, (_, next) {
      // A refresh keeps the old value with `isLoading` set — skip it.
      if (next.isLoading || !next.hasValue) return;
      final theme = next.value?.settings.theme;
      if (theme != null) ref.read(themeModeProvider.notifier).apply(theme);
    });
    final current = _destinations[navigationShell.currentIndex];
    return Scaffold(
      backgroundColor: context.colors.ivory,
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
/// but only the current one is on screen. On a switch the new tab fades in
/// *over* the old one, which stays put underneath until the fade ends — a
/// crossfade, never a blank frame (the old tab used to vanish at once, so
/// the body blinked to the background while the nav pill was still
/// gliding). Timed with the nav pill. Hidden tabs are offstage with their
/// tickers paused; the outgoing one ignores touches while it fades.
class FadeBranchContainer extends StatefulWidget {
  const FadeBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  /// Matches the bottom nav's pill glide.
  static const duration = Duration(milliseconds: 280);

  @override
  State<FadeBranchContainer> createState() => _FadeBranchContainerState();
}

class _FadeBranchContainerState extends State<FadeBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: FadeBranchContainer.duration,
    value: 1,
  )..addStatusListener(_onFade);
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _fade,
    curve: Curves.easeOutCubic,
  );

  /// The tab being faded out of, shown under the new one until the fade
  /// completes.
  int? _previous;

  void _onFade(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previous != null) {
      setState(() => _previous = null);
    }
  }

  @override
  void didUpdateWidget(FadeBranchContainer old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      _previous = old.currentIndex;
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.currentIndex;
    final previous = _previous;
    // Paint order: hidden tabs, then the outgoing one, then the incoming
    // one on top. Keyed, so reordering never rebuilds a tab's state.
    final order = [
      for (var i = 0; i < widget.children.length; i++)
        if (i != current && i != previous) i,
      ?previous,
      current,
    ];
    return ColoredBox(
      color: context.colors.ivory,
      child: Stack(
        fit: StackFit.expand,
        children: [for (final i in order) _branch(i, widget.children[i])],
      ),
    );
  }

  Widget _branch(int i, Widget child) {
    final active = i == widget.currentIndex;
    final outgoing = i == _previous;
    return KeyedSubtree(
      key: ValueKey(i),
      // Same widget shape in every state, so a tab's state survives.
      child: Offstage(
        offstage: !active && !outgoing,
        child: TickerMode(
          enabled: active,
          child: IgnorePointer(
            ignoring: !active,
            child: FadeTransition(
              opacity: active ? _opacity : kAlwaysCompleteAnimation,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
