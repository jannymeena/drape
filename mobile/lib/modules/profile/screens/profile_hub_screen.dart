import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/network_provider.dart';
import '../../../shared/providers/theme_mode_provider.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/tab_top_bar.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../auth/auth_controller.dart';
import '../../auth/screens/welcome_screen.dart';
import '../../my_outfits/screens/my_outfits_screen.dart';
import '../../wardrobe/screens/weekly_recap_screen.dart';
import '../models/profile_hub.dart';
import '../profile_hub_service.dart';
import '../profile_labels.dart';
import '../profile_service.dart';
import '../settings_service.dart';
import '../widgets/hub_widgets.dart';
import '../widgets/profile_edit_sheet.dart';
import '../widgets/profile_edit_sheets.dart';
import 'delete_account_screen.dart';
import 'email_password_settings_screen.dart';
import 'export_my_data_screen.dart';
import 'feature_request_screen.dart';
import 'help_center_hub_screen.dart';
import 'invite_earn_screen.dart';
import 'privacy_and_data_screen.dart';
import 'pro_upgrade_sheet.dart';
import 'profile_photo_flow.dart';
import '../widgets/measurements_sheet.dart';
import '../../../shared/widgets/app_switch.dart';

/// The Profile tab (`handoff/Profile_Settings/profile_settings_hub_zoura`):
/// one scrolling page for the style profile and every setting — header,
/// Invite & Earn, About You, Your Style, My Zoura, Account, Notifications,
/// Preferences, Privacy and Data, Help and About, Sign Out. The search icon
/// filters rows by their text.
class ProfileHubScreen extends ConsumerStatefulWidget {
  static const path = '/profile';
  static const name = 'profile';

  const ProfileHubScreen({super.key, this.edit});

  /// An edit to open on arrival (`?edit=measurements`).
  final String? edit;

  @override
  ConsumerState<ProfileHubScreen> createState() => _ProfileHubScreenState();
}

class _ProfileHubScreenState extends ConsumerState<ProfileHubScreen> {
  static final _termsUrl = Uri.parse('https://zoura.style/terms');
  static final _privacyUrl = Uri.parse('https://zoura.style/privacy');

  bool _searching = false;
  final _search = TextEditingController();
  String _version = '';

  @override
  void initState() {
    super.initState();
    _openRequestedEdit();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(
          () => _version = 'Zoura ${info.version} (Build ${info.buildNumber})',
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant ProfileHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Profile is a kept-alive tab: a later nudge tap reaches this same State.
    if (widget.edit != oldWidget.edit) _openRequestedEdit();
  }

  /// `/profile?edit=measurements` (Today and Shop's "add your measurements"
  /// nudges) opens the measurements sheet over the hub. The param is dropped
  /// from the URL first, so the next nudge tap is a fresh change and opens
  /// the sheet again (and switching back to the tab doesn't).
  void _openRequestedEdit() {
    if (widget.edit != 'measurements') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.goNamed(ProfileHubScreen.name);
      _measurements();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  /// PATCH /settings, then refresh the hub; failures surface as a snackbar.
  /// True when saved (the sliding toggles slide back on false).
  Future<bool> _setting(Map<String, dynamic> changes) async {
    // Held before the await: the screen may be gone when the save returns,
    // and the hub must still refresh.
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(settingsServiceProvider).updateSettings(changes);
      container.invalidate(profileHubProvider);
      return true;
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
      return false;
    }
  }

  Future<void> _personalize(bool on) async {
    try {
      final message = await saveStyleChanges(
        ProviderScope.containerOf(context, listen: false),
        {'personalize': on},
      );
      if (mounted) showDrapeToast(context, message);
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    }
  }

  Future<void> _open(Uri url) async {
    if (!await launchUrl(url, mode: LaunchMode.externalApplication) &&
        mounted) {
      _toast("Couldn't open the page.");
    }
  }

  Future<void> _editName(ProfileHub hub) async {
    final user = await ref.read(currentUserProvider.future);
    if (!mounted) return;
    final saved = await AppBottomSheet.show<bool>(
      context,
      builder: (_) =>
          _NameSheet(initial: hub.account.displayName, userId: user.id),
    );
    if (saved == true) ref.invalidate(profileHubProvider);
  }

  Future<void> _reminderTime(ProfileHub hub) async {
    final parts = hub.settings.outfitReminderTime.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (picked == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    await _setting({
      'outfit_reminder_time': '${two(picked.hour)}:${two(picked.minute)}',
    });
  }

  /// The currencies offered (code, label). With one, the Currency row just
  /// shows it; add another to bring the picker back.
  static const _currencies = [('CAD', 'Canadian dollar (CAD \$)')];

  Future<void> _currency(ProfileHub hub) async {
    final picked = await AppBottomSheet.show<String>(
      context,
      builder: (c) => AppBottomSheet(
        title: 'Currency',
        child: Column(
          children: [
            for (final (code, label) in _currencies)
              OptionCard(
                label: label,
                selected: hub.settings.currency == code,
                current: hub.settings.currency == code,
                onTap: () => Navigator.of(c).pop(code),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked != hub.settings.currency) {
      await _setting({'currency': picked});
    }
  }

  String _reminderLabel(String hhmm) {
    final parts = hhmm.split(':');
    final t = TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    return 'Daily at ${t.format(context)}';
  }

  /// The edit for the next thing worth adding (the completeness card's tap).
  void _completeNext(ProfileHub hub) {
    final p = hub.style;
    if (p.shoppingStyle == null) {
      ProfileEditSheets.gender(context, ref, p);
    } else if (p.bodyShape == null) {
      ProfileEditSheets.bodyShape(context, ref, p, onHelp: _measurements);
    } else if (!hub.measurementsComplete) {
      _measurements();
    } else if (p.sizes.isEmpty) {
      ProfileEditSheets.sizes(context, ref, p);
    } else if (p.skinShade == null || p.undertone == null) {
      ProfileEditSheets.skinTone(context, ref, p);
    } else if (p.styleAesthetics.isEmpty) {
      ProfileEditSheets.styles(context, ref, p);
    } else if (p.colorPalettes.isEmpty) {
      ProfileEditSheets.colours(context, ref, p);
    } else if (p.fitTops == null || p.fitBottoms == null) {
      ProfileEditSheets.fit(context, ref, p);
    } else if (p.accessories == null) {
      ProfileEditSheets.accessories(context, ref, p);
    } else if (p.budgetBand == null && p.brandTier == null) {
      ProfileEditSheets.budget(context, ref, p);
    } else if (p.occupations.isEmpty) {
      ProfileEditSheets.work(context, ref, p);
    } else if (p.styleGoals.isEmpty) {
      ProfileEditSheets.goals(context, ref, p);
    } else if (p.ageRange == null) {
      ProfileEditSheets.age(context, ref, p);
    }
  }

  void _measurements() => showMeasurementsSheet(context);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(profileHubProvider);
    // Fetched alongside, so the Measurements sheet opens filled in.
    ref.watch(profileMeasurementsProvider);
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: async.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: context.colors.espresso),
          ),
          error: (e, _) => _LoadError(
            message: e is ApiException
                ? e.message
                : "Couldn't load your profile.",
            onRetry: () => ref.invalidate(profileHubProvider),
          ),
          data: (hub) => RefreshIndicator(
            color: context.colors.espresso,
            onRefresh: () => ref.refresh(profileHubProvider.future),
            child: _body(hub),
          ),
        ),
      ),
    );
  }

  Widget _body(ProfileHub hub) {
    final p = hub.style;
    final query = _search.text.trim().toLowerCase();
    List<HubRow> filter(List<HubRow> rows) => query.isEmpty
        ? rows
        : rows
              .where((r) => r.searchText.toLowerCase().contains(query))
              .toList();

    final about = filter([
      HubRow(
        icon: Icons.person_outline,
        title: 'Gender',
        subtitle: ProfileLabels.gender(p),
        onTap: () => ProfileEditSheets.gender(context, ref, p),
      ),
      HubRow(
        icon: Icons.cake_outlined,
        title: 'Age range',
        subtitle: ProfileLabels.age(p),
        onTap: () => ProfileEditSheets.age(context, ref, p),
      ),
      HubRow(
        icon: Icons.accessibility_new,
        title: 'Body shape',
        subtitle: ProfileLabels.bodyShape(p),
        onTap: () =>
            ProfileEditSheets.bodyShape(context, ref, p, onHelp: _measurements),
      ),
      HubRow(
        icon: Icons.palette_outlined,
        title: 'Skin tone and undertone',
        subtitle: ProfileLabels.skin(p),
        onTap: () => ProfileEditSheets.skinTone(context, ref, p),
      ),
      HubRow(
        icon: Icons.straighten,
        title: 'Measurements',
        subtitle: ProfileLabels.measurements(hub.measurementsAdded),
        onTap: _measurements,
      ),
      HubRow(
        icon: Icons.checkroom_outlined,
        title: 'Sizes',
        subtitle: ProfileLabels.sizes(p.sizes),
        onTap: () => ProfileEditSheets.sizes(context, ref, p),
      ),
    ]);
    final style = filter([
      HubRow(
        icon: Icons.style_outlined,
        title: 'Styles',
        subtitle: ProfileLabels.styles(p),
        onTap: () => ProfileEditSheets.styles(context, ref, p),
      ),
      HubRow(
        icon: Icons.brush_outlined,
        title: 'Colours',
        subtitle: ProfileLabels.colours(p),
        onTap: () => ProfileEditSheets.colours(context, ref, p),
      ),
      HubRow(
        icon: Icons.fit_screen_outlined,
        title: 'Fit',
        subtitle: ProfileLabels.fit(p),
        onTap: () => ProfileEditSheets.fit(context, ref, p),
      ),
      HubRow(
        icon: Icons.watch_outlined,
        title: 'Accessories',
        subtitle: ProfileLabels.accessories(p),
        onTap: () => ProfileEditSheets.accessories(context, ref, p),
      ),
      HubRow(
        icon: Icons.sell_outlined,
        title: 'Brands and budget',
        subtitle: ProfileLabels.brandsAndBudget(p),
        onTap: () => ProfileEditSheets.budget(context, ref, p),
      ),
      HubRow(
        icon: Icons.apartment_outlined,
        title: 'Work and dress code',
        subtitle: ProfileLabels.work(p),
        onTap: () => ProfileEditSheets.work(context, ref, p),
      ),
      HubRow(
        icon: Icons.flag_outlined,
        title: 'Goals',
        subtitle: ProfileLabels.goals(p),
        onTap: () => ProfileEditSheets.goals(context, ref, p),
      ),
    ]);
    final myZoura = filter([
      HubRow(
        icon: Icons.bookmark_border,
        title: 'Saved outfits',
        subtitle: 'Looks you saved and wore',
        onTap: () => context.pushNamed(MyOutfitsScreen.name),
      ),
      HubRow(
        icon: Icons.calendar_view_week_outlined,
        title: 'Your Week in Style',
        subtitle: 'Weekly recap',
        onTap: () => context.pushNamed(WeeklyRecapScreen.name),
      ),
    ]);
    final signIn = switch (hub.account.authMethod) {
      'apple' => 'Apple ID',
      'google' => 'Google',
      _ => 'Email and password',
    };
    final account = filter([
      HubRow(
        icon: Icons.badge_outlined,
        title: 'Name',
        subtitle: hub.account.displayName,
        onTap: () => _editName(hub),
      ),
      HubRow(
        icon: Icons.mail_outline,
        title: 'Email',
        subtitle: hub.account.email,
        onTap: hub.account.authMethod == 'email'
            ? () => context.pushNamed(EmailPasswordSettingsScreen.name)
            : null,
      ),
      HubRow(
        icon: Icons.fingerprint,
        title: 'Sign-in method',
        subtitle: signIn,
        onTap: hub.account.authMethod == 'email'
            ? () => context.pushNamed(EmailPasswordSettingsScreen.name)
            : null,
      ),
      HubRow(
        icon: Icons.card_membership_outlined,
        title: 'Subscription',
        subtitle: _planLine(hub.plan),
        onTap: () => _subscription(hub.plan),
        trailing: hub.plan.isPro
            ? const HubPill('Pro', positive: true)
            : HubPill(
                'Unlock Pro',
                onTap: () => showProUpgradeSheet(context, ref),
              ),
      ),
    ]);
    final notifications = filter([
      HubRow(
        icon: Icons.alarm,
        title: 'Outfit reminders',
        subtitle: _reminderLabel(hub.settings.outfitReminderTime),
        onTap: hub.settings.outfitReminders ? () => _reminderTime(hub) : null,
        trailing: AppSwitch(
          value: hub.settings.outfitReminders,
          onChanged: (v) => _setting({'outfit_reminders': v}),
        ),
      ),
    ]);
    final preferenceRows = filter([
      HubRow(
        icon: Icons.square_foot,
        title: 'Units',
        subtitle: hub.settings.unitSystem == 'imperial'
            ? 'Inches & lbs'
            : 'Centimetres & kg',
        trailing: HubMiniToggle(
          options: const [('imperial', 'in'), ('metric', 'cm')],
          selected: hub.settings.unitSystem,
          onSelected: (v) => _setting({'unit_system': v}),
        ),
      ),
      HubRow(
        icon: Icons.attach_money,
        title: 'Currency',
        subtitle: '${hub.settings.currency} (\$)',
        onTap: _currencies.length > 1 ? () => _currency(hub) : null,
      ),
    ]);
    final showTheme =
        query.isEmpty || 'theme system light dark'.contains(query);
    final privacy = filter([
      HubRow(
        icon: Icons.tune,
        title: 'Personalize with my style profile',
        subtitle: 'Off: general suggestions',
        trailing: AppSwitch(value: p.personalize, onChanged: _personalize),
      ),
      HubRow(
        icon: Icons.lock_outline,
        title: 'Your data is stored in Canada 🇨🇦',
        subtitle: 'Tap to see what we keep',
        onTap: () => context.pushNamed(PrivacyAndDataScreen.name),
      ),
      HubRow(
        icon: Icons.image_outlined,
        title: 'Manage photo and measurement data',
        subtitle: 'Your photo, measurements and body-shape checks',
        onTap: () => context.pushNamed(PrivacyAndDataScreen.name),
      ),
      HubRow(
        icon: Icons.download_outlined,
        title: 'Download my data',
        subtitle: 'Wardrobe and history as a file',
        onTap: () => context.pushNamed(ExportMyDataScreen.name),
      ),
      HubRow(
        icon: Icons.delete_forever_outlined,
        title: 'Delete my account',
        subtitle: 'Permanently remove profile & styles',
        danger: true,
        onTap: () => context.pushNamed(DeleteAccountScreen.name),
      ),
    ]);
    final help = filter([
      HubRow(
        icon: Icons.help_outline,
        title: 'Help centre',
        subtitle: 'Guides, sizing FAQs, contact',
        onTap: () => context.pushNamed(HelpCenterHubScreen.name),
      ),
      HubRow(
        icon: Icons.chat_bubble_outline,
        title: 'Send feedback',
        subtitle: 'Help shape the future of Zoura',
        onTap: () => context.pushNamed(FeatureRequestScreen.name),
      ),
      HubRow(
        icon: Icons.description_outlined,
        title: 'Terms of Service',
        subtitle: 'Agreement and policies',
        onTap: () => _open(_termsUrl),
      ),
      HubRow(
        icon: Icons.policy_outlined,
        title: 'Privacy Policy',
        subtitle: 'How your data is handled',
        onTap: () => _open(_privacyUrl),
      ),
      HubRow(
        icon: Icons.info_outline,
        title: 'Version',
        subtitle: _version,
        trailing: const HubPill('Up to date', positive: true),
      ),
    ]);

    final nothing =
        query.isNotEmpty &&
        [
          about,
          style,
          myZoura,
          account,
          notifications,
          preferenceRows,
          privacy,
          help,
        ].every((s) => s.isEmpty) &&
        !showTheme;

    final rest = <Widget>[
      if (_searching) ...[
        _SearchField(controller: _search, onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
      ],
      if (query.isEmpty) ...[
        _HeaderCard(
          hub: hub,
          onPhoto: () => ProfilePhotoFlow.start(context, ref, hub),
          onName: () => _editName(hub),
          onUnlock: () => showProUpgradeSheet(context, ref),
          onComplete: () => _completeNext(hub),
        ),
        const SizedBox(height: 24),
        // Right under the user's own card.
        _InviteCard(
          activated: hub.referralInCycle,
          goal: hub.referralGoal,
          onTap: () => context.pushNamed(InviteEarnScreen.name),
        ),
        const SizedBox(height: 24),
      ],
      if (nothing)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Text(
            'Nothing matches “${_search.text}”.',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
        ),
      HubSection(
        title: 'About you',
        badge: 'Used by your stylist',
        children: about,
      ),
      if (about.isNotEmpty) const SizedBox(height: 24),
      HubSection(title: 'Your style', children: style),
      if (style.isNotEmpty) const SizedBox(height: 24),
      HubSection(title: 'My Zoura', children: myZoura),
      if (myZoura.isNotEmpty) const SizedBox(height: 24),
      HubSection(title: 'Account', children: account),
      if (account.isNotEmpty) const SizedBox(height: 24),
      HubSection(title: 'Notifications', children: notifications),
      if (notifications.isNotEmpty) const SizedBox(height: 24),
      HubSection(
        title: 'Preferences',
        children: [
          if (showTheme)
            HubSegmentedRow(
              icon: Icons.light_mode_outlined,
              title: 'Theme',
              options: const [
                ('auto', 'System'),
                ('light', 'Light'),
                ('dark', 'Dark'),
              ],
              selected: hub.settings.theme,
              onSelected: (v) async {
                // Switch the app at once; put it back if the save fails.
                final theme = ref.read(themeModeProvider.notifier);
                theme.apply(v);
                final saved = await _setting({'theme': v});
                if (!saved) theme.apply(hub.settings.theme);
                return saved;
              },
            ),
          ...preferenceRows,
        ],
      ),
      if (preferenceRows.isNotEmpty || showTheme) const SizedBox(height: 24),
      HubSection(title: 'Privacy and data', children: privacy),
      if (privacy.isNotEmpty) const SizedBox(height: 24),
      HubSection(title: 'Help and about', children: help),
      if (query.isEmpty) ...[
        const SizedBox(height: 28),
        _SignOutButton(
          onTap: () async {
            await ref.read(authControllerProvider.notifier).logout();
            if (mounted) context.goNamed(WelcomeScreen.name);
          },
        ),
        const SizedBox(height: 14),
        Text(
          '© ${DateTime.now().year} Zoura Technologies Inc. All rights reserved.',
          textAlign: TextAlign.center,
          style: HubText.subtitle(
            context,
          ).copyWith(color: context.colors.inkSoft.withValues(alpha: 0.7)),
        ),
      ],
    ];
    // The bar spans the full width like on every tab; the rest is inset.
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        TabTopBar(
          title: 'Profile',
          actions: [
            TabTopBarAction(
              icon: _searching ? Icons.close : Icons.search,
              tooltip: _searching ? 'Close search' : 'Search settings',
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _search.clear();
              }),
            ),
          ],
        ),
        for (final w in rest)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: w,
          ),
      ],
    );
  }

  /// Free: the upgrade sheet. Pro: where that Pro is managed — the store's
  /// subscriptions page, Stripe's billing portal, or (an invite reward,
  /// nothing to manage) how long it lasts.
  Future<void> _subscription(HubPlan plan) async {
    if (!plan.isPro) return showProUpgradeSheet(context, ref);
    switch (plan.source) {
      case 'app_store':
        await _open(Uri.parse('https://apps.apple.com/account/subscriptions'));
      case 'google_play':
        await _open(
          Uri.parse(
            'https://play.google.com/store/account/subscriptions'
            '?package=style.zoura.mobile',
          ),
        );
      case 'stripe':
        try {
          final r = await ref
              .read(dioProvider)
              .post<Map<String, dynamic>>('/billing/portal');
          final url = r.data?['url'] as String?;
          if (url != null) await _open(Uri.parse(url));
        } on DioException catch (e) {
          if (mounted) _toast(ApiException.fromDio(e).message);
        }
      default:
        _toast(
          plan.proUntil == null
              ? 'Your Pro is a reward from inviting friends.'
              : 'Your Pro is a reward from inviting friends — it runs '
                    'until ${_date(plan.proUntil!)}.',
        );
    }
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _planLine(HubPlan plan) {
    if (!plan.isPro) return 'Free';
    final until = plan.proUntil;
    final source = switch (plan.source) {
      'app_store' => ' · App Store',
      'google_play' => ' · Google Play',
      'invite' => ' · invite reward',
      _ => '',
    };
    if (until == null) return 'Pro$source';
    return 'Pro$source · until ${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
  }
}

// ─── Pieces ─────────────────────────────────────────────────────────────────

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: context.colors.ivoryWarm,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.tune, size: 20, color: context.colors.espressoDark),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              onChanged: onChanged,
              style: HubText.title(
                context,
              ).copyWith(fontWeight: FontWeight.w400),
              decoration: const InputDecoration(
                hintText: 'Search preferences, sizes, notifications…',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            TextButton(
              onPressed: () {
                controller.clear();
                onChanged('');
              },
              child: Text('Clear', style: HubText.subtitle(context)),
            ),
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.hub,
    required this.onPhoto,
    required this.onName,
    required this.onUnlock,
    required this.onComplete,
  });

  final ProfileHub hub;
  final VoidCallback onPhoto;
  final VoidCallback onName;
  final VoidCallback onUnlock;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final account = hub.account;
    final styleLine = ProfileLabels.styleLine(hub.style);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F512F1B),
            blurRadius: 12,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: onPhoto,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ProfileAvatar(
                      url: account.avatarUrl,
                      name: account.displayName,
                      size: 88,
                    ),
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: context.colors.espresso,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: Color(0x33000000), blurRadius: 4),
                          ],
                        ),
                        child: Icon(
                          Icons.photo_camera,
                          size: 16,
                          color: context.colors.onAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HubText.title(context).copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Edit name',
                          onPressed: onName,
                          icon: Icon(
                            Icons.edit,
                            size: 15,
                            color: context.colors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                    if (styleLine != null)
                      Text(
                        styleLine,
                        style: HubText.subtitle(context).copyWith(fontSize: 13),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        HubPill(
                          hub.plan.isPro ? 'Pro' : 'Free',
                          positive: hub.plan.isPro,
                        ),
                        if (!hub.plan.isPro) ...[
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: onUnlock,
                            child: Text(
                              'Unlock Pro',
                              style: HubText.title(context).copyWith(
                                fontSize: 12,
                                color: context.colors.espressoDark,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: context.colors.sand.withValues(alpha: 0.8)),
          const SizedBox(height: 12),
          InkWell(
            onTap: hub.percentComplete >= 100 ? null : onComplete,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Style profile ${hub.percentComplete}% complete',
                        style: HubText.title(context).copyWith(fontSize: 12),
                      ),
                    ),
                    if (hub.percentComplete < 100)
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: context.colors.inkSoft,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: hub.percentComplete / 100,
                    minHeight: 4,
                    backgroundColor: context.colors.sand,
                    valueColor: AlwaysStoppedAnimation(
                      context.colors.espresso,
                    ),
                  ),
                ),
                if (hub.nextNudge != null) ...[
                  const SizedBox(height: 6),
                  Text(hub.nextNudge!, style: HubText.subtitle(context)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The user's photo, or their initials in serif on sand.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.url,
    required this.name,
    required this.size,
  });

  final String? url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = Text(
      ProfileLabels.initials(name),
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        fontStyle: FontStyle.italic,
        color: context.colors.espressoDark,
        fontSize: size * 0.28,
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.colors.sand,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: url == null
          ? initials
          : Image.network(
              url!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => initials,
            ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.activated,
    required this.goal,
    required this.onTap,
  });

  final int activated;
  final int goal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.ivoryDim,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.colors.sand,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.redeem, color: context.colors.espressoDark),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invite friends, earn a month of Pro',
                      style: HubText.title(context).copyWith(fontSize: 14),
                    ),
                    Text(
                      '$activated of $goal friends activated',
                      style: HubText.subtitle(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < goal; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < activated
                          ? context.colors.espresso
                          : context.colors.sand,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.sand,
                foregroundColor: context.colors.espressoDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Invite Friends'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SignOutButton extends StatelessWidget {
  const _SignOutButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: FilledButton.icon(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: context.colors.sand,
        foregroundColor: context.colors.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(Icons.logout, size: 20, color: context.colors.espressoDark),
      label: const Text('Sign Out'),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 36, color: context.colors.taupe),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

/// "Name" — the display name (PATCH /users/{id}).
class _NameSheet extends ConsumerStatefulWidget {
  const _NameSheet({required this.initial, required this.userId});

  final String initial;
  final String userId;

  @override
  ConsumerState<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends ConsumerState<_NameSheet> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProfileEditSheet(
      title: 'Name',
      subtitle: 'How Zoura greets you.',
      canSave: _name.text.trim().isNotEmpty,
      dirty: _name.text.trim() != widget.initial,
      onSave: (c) async {
        final user = await c
            .read(profileServiceProvider)
            .updateProfile(
              userId: widget.userId,
              displayName: _name.text.trim(),
            );
        c.read(authControllerProvider.notifier).applyCurrentUser(user);
        c.invalidate(profileHubProvider);
        return 'Saved';
      },
      child: TextField(
        controller: _name,
        maxLength: 120,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Your name'),
      ),
    );
  }
}
