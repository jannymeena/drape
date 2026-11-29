import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/analytics_provider.dart';
import '../../../shared/providers/push_provider.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/app_typography.dart';
import '../../../shared/widgets/analytics_screen_view.dart';
import '../../../shared/widgets/buy_pill.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../../shared/widgets/shimmer_skeleton.dart';
import '../../onboarding/models/onboarding_status.dart';
import '../../onboarding/onboarding_service.dart';
import '../../profile/profile_service.dart';
import '../../profile/screens/profile_hub_screen.dart';
import '../../shop/models/shop.dart';
import '../../shop/screens/gap_analysis_screen.dart';
import '../../shop/shop_service.dart';
import '../../wardrobe/widgets/add_to_wardrobe_sheet.dart';
import '../../wardrobe/widgets/starter_seed_card.dart';
import '../day_plans_controller.dart';
import '../models/day_plan.dart';
import '../models/log_outfit_result.dart';
import '../models/outfit.dart';
import '../models/today_dashboard.dart';
import '../models/usage.dart';
import '../../my_outfits/screens/my_outfits_screen.dart';
import '../../notifications/notifications_controller.dart';
import '../../notifications/screens/notifications_screen.dart';
import '../today_controller.dart';
import '../widgets/change_outfit_sheet.dart';
import '../widgets/mix_match_sheet.dart';
import '../widgets/outfit_card.dart';
import '../widgets/outfit_card_skeleton.dart';
import '../widgets/outfit_carousel.dart';
import '../widgets/plan_day_sheet.dart';
import '../widgets/plan_today_card.dart';
import '../widgets/pro_soft_nudge.dart';
import '../../profile/screens/free_vs_pro_screen.dart';
import '../../profile/screens/pro_upgrade_sheet.dart';
import '../widgets/resume_banner.dart';
import '../widgets/shop_the_look_sheet.dart';
import '../widgets/today_shop_section.dart';
import '../widgets/usage_meter.dart';
import '../widgets/weather_chip.dart';
import '../widgets/week_plan_strip.dart';
import 'ai_reasoning_detail_screen.dart';
import 'plan_week_screen.dart';

/// Page gutter (Stitch `px-4`).
const _gutter = 16.0;

class TodayDashboardScreen extends ConsumerStatefulWidget {
  static const path = '/today';
  static const name = 'today_dashboard';

  const TodayDashboardScreen({super.key});

  @override
  ConsumerState<TodayDashboardScreen> createState() =>
      _TodayDashboardScreenState();
}

class _TodayDashboardScreenState extends ConsumerState<TodayDashboardScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(analyticsProvider).capture(AnalyticsEvents.todayDashboardViewed);
    // Defer past the first frame so we don't mutate the provider during build.
    Future.microtask(
      () => ref.read(todayControllerProvider.notifier).loadFrame(),
    );
    // One-time OS notification prompt, deliberately here (post-onboarding
    // home) and not at launch/login — see MOBILE_CHANGES P3. No-op after the
    // first ask, and on platforms where push is off.
    Future.microtask(() => ref.read(pushRegistrarProvider).ensurePermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the background: refresh the frame (weather) if it's gone stale.
  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) {
      ref.read(todayControllerProvider.notifier).refreshIfStale();
      // Cheap, and the week may have moved on (or changed on another device).
      ref.read(dayPlansProvider.notifier).load();
    }
  }

  Future<void> _onRegenerate(String outfitId) async {
    try {
      await ref.read(todayControllerProvider.notifier).regenerate(outfitId);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 429) {
        _showLimitDialog(e);
      } else {
        _showError(e.message);
      }
    }
  }

  /// Change it: Regenerate runs the card's regenerate; "Update this outfit"
  /// (reasons + kept pieces) waits on the constrained-regenerate endpoint.
  Future<void> _onChange(Outfit outfit) async {
    final result = await ChangeOutfitSheet.show(context, outfit);
    if (!mounted || result == null) return;
    switch (result) {
      case ChangeRegenerate():
        await _onRegenerate(outfit.id);
      case ChangeUpdate():
        _comingSoon('Updating an outfit from your feedback');
    }
  }

  Future<void> _onLogWorn(String outfitId) async {
    try {
      final result = await ref
          .read(todayControllerProvider.notifier)
          .logWorn(outfitId);
      if (!mounted) return;
      // The log also wears each item, which moves the Profile stats.
      ref.invalidate(profileIntelligenceProvider);
      _showToast(result.toast);
    } on ApiException catch (e) {
      if (!mounted) return;
      _showError(e.message);
    }
  }

  /// Optimistic favorite toggle; the controller reverts the heart on failure.
  Future<void> _onFavorite(String outfitId) async {
    try {
      await ref.read(todayControllerProvider.notifier).toggleFavorite(outfitId);
    } on ApiException catch (e) {
      if (mounted) _showError(e.message);
    }
  }

  /// Server-authored toast (message + colour + duration) from `POST .../log`,
  /// rendered in the shared styled-toast shape.
  void _showToast(LogOutfitToast toast) {
    showDrapeToast(
      context,
      toast.message,
      background: _hexColor(toast.background) ?? AppColors.espresso,
      duration: Duration(milliseconds: toast.durationMs),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.espressoDeep,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Placeholder for the Today sub-screens still being built (planning,
  /// Change it, notifications, favourites).
  void _comingSoon(String what) {
    showDrapeToast(
      context,
      '$what is coming soon.',
      icon: Icons.schedule,
      background: AppColors.espressoDeep,
    );
  }

  /// Weekly free-tier cap hit (429 `limit_reached`). The backend message already
  /// names the count + reset time; the CTA points at the (unbuilt) paywall.
  void _showLimitDialog(ApiException e) {
    ref.read(analyticsProvider).capture(AnalyticsEvents.usageLimitReached, {
      'feature': 'outfits',
      'source': 'generate',
    });
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.ivory,
        title: const Text('Weekly limit reached'),
        content: Text(e.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              ref
                  .read(analyticsProvider)
                  .capture(AnalyticsEvents.proUpgradeTappedFromLimit);
              Navigator.of(dialogContext).pop();
              context.goNamed(FreeVsProScreen.name);
            },
            child: const Text('Upgrade'),
          ),
        ],
      ),
    );
  }

  Color? _hexColor(String hex) {
    final cleaned = hex.replaceFirst('#', '');
    if (cleaned.length != 6) return null;
    final value = int.tryParse(cleaned, radix: 16);
    return value == null ? null : Color(0xFF000000 | value);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(todayControllerProvider);
    // Today's outfits are styled for the day's plan: when it's saved or
    // cleared (here, on Plan your week, or in Mix & match), restyle.
    ref.listen<String?>(_todayPlanKey, (_, next) {
      final today = ref.read(todayControllerProvider);
      final dashboard = today.dashboard;
      if (dashboard == null || today.frameLoading) return;
      if (next != dashboard.planKey) {
        ref.read(todayControllerProvider.notifier).planChanged();
      }
    });

    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(bottom: false, child: _body(state)),
    );
  }

  Widget _body(TodayState state) {
    if (!state.hasData) {
      if (state.frameLoading) return _FrameLoading(appBar: _appBar());
      if (state.frameError != null) {
        return _DashboardError(
          message: state.frameError!.message,
          onRetry: () => ref.read(todayControllerProvider.notifier).loadFrame(),
        );
      }
      return const SizedBox.shrink();
    }

    final dashboard = state.dashboard!;
    final cards = _carouselCards(state, dashboard);
    final shop = _shopSection(state);
    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(onboardingStatusProvider);
        return Future.wait([
          ref.read(todayControllerProvider.notifier).loadFrame(),
          ref.read(dayPlansProvider.notifier).load(),
        ]);
      },
      child: CustomScrollView(
        slivers: [
          _appBar(),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(_gutter, 8, _gutter, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                _Greeting(
                  name: dashboard.user.name,
                  weather: _weatherChip(dashboard),
                ),
                ..._contextChips(dashboard),
                ..._resumeBanner(),
                ..._starterBanner(dashboard),
                const SizedBox(height: 20),
                if (!dashboard.wardrobeReady) ...[
                  _AddItemsEmptyState(missingRoles: dashboard.missingRoles),
                  // The gap the carousel leaves under a card.
                  const SizedBox(height: 20),
                ],
              ]),
            ),
          ),
          if (dashboard.wardrobeReady)
            SliverToBoxAdapter(child: OutfitCarousel(children: cards)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, 16),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                ..._usageMeter(state.usage),
                const SizedBox(height: 32),
                _weekStrip(dashboard),
                if (shop != null) ...[const SizedBox(height: 32), shop],
                if (dashboard.weather != null &&
                    dashboard.weatherAttribution != null) ...[
                  const SizedBox(height: 12),
                  // WeatherKit: the Apple Weather mark + data-sources link
                  // must be shown wherever its data is; Apple sets no
                  // placement, so it closes the screen that shows the pill.
                  Center(
                    child: WeatherAttributionLine(
                      attribution: dashboard.weatherAttribution!,
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _appBar() {
    return _TodayAppBar(
      unreadNotifications: ref.watch(unreadNotificationsProvider),
      onNotifications: () => context.pushNamed(NotificationsScreen.name),
      onFavourites: () => context.pushNamed(MyOutfitsScreen.name),
    );
  }

  /// Today's plan as the frame keys it (`occasion|dress_level`); null when
  /// today isn't planned.
  static final _todayPlanKey = dayPlansProvider.select((plans) {
    final plan = plans[appToday()];
    return plan == null
        ? null
        : TodayDashboard.planKeyOf(plan.occasion.wire, plan.dress.wire);
  });

  /// The carousel: with no plan for today, the "What's on today?" card;
  /// otherwise today's looks in slot order, a skeleton while they're being
  /// styled, or a retry card when that failed.
  List<Widget> _carouselCards(TodayState state, TodayDashboard dashboard) {
    if (dashboard.needsPlan) {
      return [PlanTodayCard(onPlan: () => _planDay(dashboard, appToday()))];
    }
    final planLabel =
        ref.watch(dayPlansProvider)[appToday()]?.occasion.label;
    final cards = <Widget>[
      for (final (i, outfit) in dashboard.outfits.indexed)
        _outfitCard(state, outfit, featured: i == 0),
    ];
    if (state.styling) {
      cards.add(OutfitCardSkeleton(occasionLabel: planLabel));
    } else if (state.stylingError case final error?) {
      cards.add(
        OutfitOccasionRetryCard(
          occasionLabel: planLabel ?? "today's",
          message: error.message,
          onRetry: () =>
              ref.read(todayControllerProvider.notifier).retryStyling(),
        ),
      );
    }
    return cards;
  }

  Widget _outfitCard(
    TodayState state,
    Outfit outfit, {
    required bool featured,
  }) {
    return OutfitCard(
      outfit: OutfitCardData.fromOutfit(outfit),
      featured: featured,
      expand: true,
      regenerating: state.regeneratingIds.contains(outfit.id),
      logging: state.loggingIds.contains(outfit.id),
      onRegenerate: () => _onRegenerate(outfit.id),
      onLogWorn: () => _onLogWorn(outfit.id),
      onShopTheLook: () => ShopTheLookSheet.show(context, outfit),
      onMix: () => MixMatchSheet.show(context, outfit),
      onChange: () => _onChange(outfit),
      onFavorite: () => _onFavorite(outfit.id),
      onLearnMore: () => context.goNamed(
        AiReasoningDetailScreen.name,
        pathParameters: {'id': outfit.id},
      ),
    );
  }

  /// Weather pill (its required source credit sits at the bottom of the
  /// screen). The "rain from 5 pm" and day-plan pills join once the backend
  /// sends forecast + plans.
  /// The weather pill, shown on the date line (right side).
  Widget? _weatherChip(TodayDashboard dashboard) {
    final w = dashboard.weather;
    if (w == null) return null;
    final condition = weatherConditionLabel(w.condition);
    return TodayContextChip(
      icon: weatherConditionIcon(w.condition),
      label:
          '${w.tempC.round()}°C, feels ${w.feelsLikeC.round()}°'
          '${condition == null ? '' : ' · $condition'}',
    );
  }

  /// Today's plan pill, on its own line under the date + weather.
  List<Widget> _contextChips(TodayDashboard dashboard) {
    final plan = ref.watch(dayPlansProvider)[appToday()];
    if (plan == null) return const [];
    return [
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: TodayContextChip(
          icon: plan.occasion.icon,
          tone: TodayChipTone.plan,
          label:
              '${plan.note.isEmpty ? plan.occasion.label : plan.note}'
              ' · ${plan.dress.label}',
          onTap: () => _planDay(dashboard, appToday()),
        ),
      ),
    ];
  }

  /// Opens Plan the day for [date]; today's sheet shows the current weather.
  void _planDay(TodayDashboard dashboard, DateTime date) {
    final w = dashboard.weather;
    final isToday = daysFromToday(date) == 0;
    final condition = w == null ? null : weatherConditionLabel(w.condition);
    PlanDaySheet.open(
      context,
      ref,
      date,
      weatherLabel: isToday && w != null
          ? '${w.tempC.round()}°C${condition == null ? '' : ' · $condition'}'
          : null,
      weatherIcon: w == null ? null : weatherConditionIcon(w.condition),
    );
  }

  /// "Complete your ZOURA profile" nudge — shown while measurements are
  /// incomplete (CTO doc 2, Screen 5). Progress comes from the backend
  /// `GET /profile/onboarding-status` payload (`measurement_steps_completed`
  /// + `next_incomplete_step`); a null next step means the 7 required are in
  /// (weight is optional) and the nudge stops. Hidden while the fetch is
  /// loading or failed (best-effort, like the capacity banner).
  List<Widget> _resumeBanner() {
    final async = ref.watch(onboardingStatusProvider);
    if (async is! AsyncData<OnboardingStatus>) return const [];
    final status = async.value;
    if (status.nextIncompleteStep == null) return const [];
    return [
      const SizedBox(height: 20),
      AnalyticsScreenView(
        event: AnalyticsEvents.resumeBannerShown,
        child: ResumeBanner(
          stepsDone: status.measurementStepsCompleted,
          onTap: () {
            ref
                .read(analyticsProvider)
                .capture(AnalyticsEvents.resumeBannerTapped);
            context.goNamed(ProfileHubScreen.name, queryParameters: const {'edit': 'measurements'});
          },
        ),
      ),
    ];
  }

  /// "Enable wardrobe mode": while Today styles from the starter wardrobe
  /// (backend `wardrobe_mode`), the Wardrobe tab's seed card — 15-item ring
  /// and the categories still short of target. Not dismissible; left out
  /// while the counts load. Tapping it opens the add sheet.
  List<Widget> _starterBanner(TodayDashboard dashboard) {
    if (dashboard.wardrobeMode != WardrobeMode.starter) return const [];
    final progress = ref.watch(starterSeedProgressProvider).valueOrNull;
    if (progress == null) return const [];
    return [
      const SizedBox(height: 20),
      AnalyticsScreenView(
        event: AnalyticsEvents.starterWardrobeBannerShown,
        properties: const {'source': 'starter'},
        child: StarterSeedCard(
          progress: progress,
          onTap: () {
            ref
                .read(analyticsProvider)
                .capture(AnalyticsEvents.starterWardrobeAddItemsTapped);
            showAddToWardrobeSheet(context, ref);
          },
        ),
      ),
    ];
  }

  /// Free-tier meter, always on for free users; the 75 / 90 / 100% thresholds
  /// keep firing the same analytics events the old banner did.
  List<Widget> _usageMeter(CurrentWeekUsage? usage) {
    if (usage == null || usage.isPro) return const [];
    final c = usage.outfits;
    void upgrade() {
      ref.read(analyticsProvider).capture(AnalyticsEvents.upgradeTapped, {
        'source': 'usage_banner',
      });
      showProUpgradeSheet(context, ref);
    }

    // Display-only for now: the meter reads "x of 10" per the redesign while
    // the backend still enforces its own weekly cap (21). The count is
    // capped at 10 so it never shows "15 of 10". Use c.limit again once the
    // backend cap changes (BACKEND_CHANGES 1.0). Analytics below stay on the
    // backend's real percentage.
    const shownLimit = 10;
    Widget meter = UsageMeter(
      used: c.used > shownLimit ? shownLimit : c.used,
      limit: shownLimit,
      onUpgrade: upgrade,
    );
    if (c.percentage >= 75) {
      final level = c.percentage >= 100
          ? 'blocked'
          : (c.percentage >= 90 ? 'urgent' : 'soft');
      meter = AnalyticsScreenView(
        // Blocked (100%) is the hard stop; below that it's a warning.
        event: level == 'blocked'
            ? AnalyticsEvents.usageLimitReached
            : AnalyticsEvents.usageLimitWarningShown,
        properties: {'feature': 'outfits', 'level': level},
        child: meter,
      );
    }
    if (c.percentage >= 100) {
      // The week's ideas are used up: the inline Pro nudge under the meter.
      return [
        meter,
        const SizedBox(height: 12),
        ProSoftNudge(
          resetsAt: usage.nextReset,
          onSeePro: () => showProUpgradeSheet(context, ref),
          onExplore: () => context.pushNamed(FreeVsProScreen.name),
        ),
      ];
    }
    return [meter];
  }

  /// "Your next 7 days": today is always styled (filled); other days are
  /// filled once planned (Plan the day / Plan your week).
  Widget _weekStrip(TodayDashboard dashboard) {
    final plans = ref.watch(dayPlansProvider);
    final dates = nextSevenDays();
    final days = [
      for (final (i, date) in dates.indexed)
        WeekDayCell(
          date: date,
          status: plans[date] == null
              ? WeekDayStatus.open
              : WeekDayStatus.planned,
          isToday: i == 0,
          icon: plans[date]?.occasion.icon ?? Icons.checkroom,
        ),
    ];
    final tomorrow = dates[1];
    final plan = plans[tomorrow];
    return WeekPlanStrip(
      days: days,
      onPlanWeek: () => context.pushNamed(PlanWeekScreen.name),
      onDayTap: (date) => _planDay(dashboard, date),
      tomorrow: plan == null
          ? const TomorrowSummary(
              title: 'Tomorrow · No plan yet',
              subtitle: "Tell us what's on and we'll style it tonight",
              actionLabel: 'Plan',
              planned: false,
            )
          : TomorrowSummary(
              title: 'Tomorrow · ${plan.title} · ${plan.dress.label}',
              subtitle: 'Your outfit will be ready by 10 pm',
              actionLabel: 'Edit',
              planned: true,
            ),
      onTomorrowAction: () => _planDay(dashboard, tomorrow),
    );
  }

  /// "Shop the look": the server's picks for today (`GET /today/shop` —
  /// three of the starter look's pieces; in wardrobe mode what today's look
  /// is missing, what pairs with it, the wardrobe's gaps, then pieces for
  /// today's weather or occasion) under its heading, and — in wardrobe mode
  /// — the top wardrobe gap, except when the picks already are what today
  /// needs.
  Widget? _shopSection(TodayState state) {
    final shop = state.shop;
    final picks = [
      for (final p in shop?.products ?? const <ShopProduct>[])
        if (p.productUrl.isNotEmpty)
          ShopPick(
            name: p.name,
            imageUrl: p.imageUrl,
            category: p.category,
            priceText: ShopPick.formatPrice(p.priceCents, p.currency),
            url: p.productUrl,
          ),
    ];

    // No gap card in starter mode (the starter look is what's shown to shop;
    // what it lacks is the affiliate catalog's to fill), nor when the picks
    // already are what today needs.
    final starter = state.dashboard?.wardrobeMode == WardrobeMode.starter;
    final topGap = starter || shop?.kind == 'missing'
        ? null
        : ref.watch(gapAnalysisProvider).valueOrNull?.gaps.firstOrNull;
    final gap = topGap == null
        ? null
        : GapPick(
            title: 'Fill a gap: ${topGap.category}',
            body: topGap.outfitsUnlocked > 1
                ? '${topGap.reason} One new piece unlocks about '
                      '${topGap.outfitsUnlocked} outfits with what you own.'
                : topGap.reason,
          );

    if (picks.isEmpty && gap == null) return null;
    return TodayShopSection(
      subtitle: picks.isEmpty ? null : shop?.title,
      picks: picks,
      gap: gap,
      onPickTap: (p) => openProductLink(context, p.url),
      onViewGap: () => context.goNamed(GapAnalysisScreen.name),
    );
  }
}

/// Pinned "Today" bar: serif title, notifications bell, favourites heart.
/// (Profile lives in the bottom nav.)
class _TodayAppBar extends StatelessWidget {
  final VoidCallback onNotifications;
  final VoidCallback onFavourites;

  /// Unread count; > 0 puts a red dot on the bell.
  final int unreadNotifications;
  const _TodayAppBar({
    required this.onNotifications,
    required this.onFavourites,
    this.unreadNotifications = 0,
  });

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      backgroundColor: AppColors.ivory,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 2,
      shadowColor: const Color(0x14512F1B),
      toolbarHeight: 60,
      centerTitle: false,
      titleSpacing: 24,
      title: Text(
        'Today',
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          color: AppColors.espressoDark,
          fontWeight: FontWeight.w500,
        ),
      ),
      actions: [
        IconButton(
          tooltip: unreadNotifications > 0
              ? 'Notifications, $unreadNotifications unread'
              : 'Notifications',
          icon: Badge(
            isLabelVisible: unreadNotifications > 0,
            smallSize: 8,
            backgroundColor: const Color(0xFFC24040),
            child: const Icon(
              Icons.notifications_none,
              color: AppColors.espressoDark,
            ),
          ),
          onPressed: onNotifications,
        ),
        IconButton(
          tooltip: 'Favourites',
          icon: const Icon(
            Icons.favorite_border,
            color: AppColors.espressoDark,
          ),
          onPressed: onFavourites,
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

/// First-paint skeleton shown only briefly while the (fast) read-only frame
/// loads and no cached dashboard is available — never a full-screen spinner.
class _FrameLoading extends StatelessWidget {
  final Widget appBar;
  const _FrameLoading({required this.appBar});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        appBar,
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(_gutter, 8, _gutter, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate.fixed([
              // These bars stand in for the greeting + date, so their metrics
              // mirror it — otherwise the heading visibly jumps when the frame
              // lands. Align is what makes the width stick: ShimmerSkeleton
              // sizes itself with a Container, whose width loses to the tight
              // cross-axis constraints a SliverList child is handed.
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 240,
                  child: ShimmerSkeleton(
                    height: 36,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                ),
              ),
              SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(width: 90, child: ShimmerSkeleton(height: 14)),
              ),
              SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 200,
                  child: ShimmerSkeleton(
                    height: 28,
                    borderRadius: BorderRadius.all(Radius.circular(999)),
                  ),
                ),
              ),
              SizedBox(height: 24),
            ]),
          ),
        ),
        const SliverToBoxAdapter(
          child: OutfitCarousel(
            children: [OutfitCardSkeleton(), OutfitCardSkeleton()],
          ),
        ),
      ],
    );
  }
}

class _DashboardError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _DashboardError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              color: AppColors.taupe,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

/// Shown when the wardrobe is too small to generate outfits — distinct from the
/// generating (skeleton) and error states.
class _AddItemsEmptyState extends StatelessWidget {
  /// Roles that would complete a look (`bottom`, `shoes`…) — named in the
  /// copy when there are a few.
  final List<String> missingRoles;

  const _AddItemsEmptyState({this.missingRoles = const []});

  static const _names = {
    'top': 'a top',
    'bottom': 'a bottom',
    'dress': 'a dress',
    'shoes': 'shoes',
    'outerwear': 'a layer',
    'accessory': 'an accessory',
  };

  /// "a bottom", "a bottom and shoes", "a top, a bottom or a dress"… — the
  /// pieces of the nearest complete look ([missingRoles] lists ties too, so
  /// a dress or a bottom both count).
  String? get _missing {
    final names = [
      for (final r in missingRoles)
        if (_names[r] != null) _names[r]!,
    ];
    if (names.isEmpty || names.length > 3) return null;
    if (names.length == 1) return names.single;
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  @override
  Widget build(BuildContext context) {
    final missing = _missing;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: todayCardShadow,
      ),
      child: Column(
        children: [
          const Icon(
            Icons.checkroom_outlined,
            color: AppColors.taupe,
            size: 44,
          ),
          const SizedBox(height: 12),
          Text(
            missing == null
                ? 'Add a few wardrobe items to start getting daily outfits.'
                : 'Add $missing to your wardrobe to complete a look for today.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Outfits are styled from your own clothes. Head to the Wardrobe '
            'tab to add or scan them.',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.taupe),
          ),
        ],
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  final String name;

  /// Sits at the right end of the date line; shrinks (ellipsis) before the
  /// date does.
  final Widget? weather;
  const _Greeting({required this.name, this.weather});

  String _prefix(DateTime now) {
    final h = now.hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final date = '${weekdayShort(now)}, ${monthShort(now)} ${now.day}'
        .toUpperCase();
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One line: a long name is cut with an ellipsis rather than
        // wrapping onto a second line.
        Text(
          '${_prefix(now)}, $name',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.greeting,
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              date,
              style: text.labelMedium?.copyWith(
                color: AppColors.taupe,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.8,
              ),
            ),
            if (weather != null) ...[
              const SizedBox(width: 12),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: weather),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
