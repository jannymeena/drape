import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../profile_hub_service.dart';
import '../widgets/hub_widgets.dart';
import '../widgets/profile_edit_sheet.dart';
import 'delete_account_screen.dart';
import 'export_my_data_screen.dart';

/// Privacy and Data (`handoff/Profile_Settings/privacy_and_data_zoura`): the
/// personalization switch, what Zoura keeps (all stored in Canada), and the
/// data actions — delete measurements, download, delete account. Loading and
/// error states follow the design's skeleton / "Couldn't load" frames.
class PrivacyAndDataScreen extends ConsumerWidget {
  static const path = 'privacy';
  static const name = 'profile_privacy_and_data';

  const PrivacyAndDataScreen({super.key});

  static final _privacyUrl = Uri.parse('https://zoura.style/privacy');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(profileHubProvider);
    return Scaffold(
      backgroundColor: AppColors.ivory,
      appBar: AppBar(
        backgroundColor: AppColors.ivory,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Privacy and Data',
          style: HubText.title(context).copyWith(fontSize: 17),
        ),
      ),
      body: async.when(
        loading: () => const _Skeleton(),
        error: (e, _) =>
            _LoadError(onRetry: () => ref.invalidate(profileHubProvider)),
        data: (hub) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Card(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Personalize with my style profile',
                          style: HubText.title(context).copyWith(fontSize: 15),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Zoura uses your style answers, wardrobe and measurements to tailor outfits '
                          'and stylist advice. If you turn this off, you’ll see general suggestions.',
                          style: HubText.subtitle(
                            context,
                          ).copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  HubSwitch(
                    value: hub.style.personalize,
                    onChanged: (v) async {
                      try {
                        final message = await saveStyleChanges(
                          ProviderScope.containerOf(context, listen: false),
                          {'personalize': v},
                        );
                        if (context.mounted) showDrapeToast(context, message);
                      } on ApiException catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(e.message)));
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'What Zoura keeps',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              'Everything below is stored in Canada (AWS ca-central-1).',
              style: HubText.subtitle(context),
            ),
            const SizedBox(height: 12),
            const _Kept(
              icon: Icons.style_outlined,
              title: 'Style answers',
              detail:
                  'Your palette, lifestyle and style preferences, to curate looks.',
            ),
            const _Kept(
              icon: Icons.straighten,
              title: 'Measurements',
              detail: 'Encrypted body measurements for fit and sizing advice.',
            ),
            const _Kept(
              icon: Icons.checkroom_outlined,
              title: 'Wardrobe photos',
              detail: 'The clothes you upload, in private storage.',
            ),
            const _Kept(
              icon: Icons.history,
              title: 'Outfit history',
              detail: 'Logged looks and wear counts, to track cost per wear.',
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.sageDim.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.sage,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Body-shape photos are analysed on your phone and never uploaded. Zoura never keeps them.',
                      style: HubText.title(context).copyWith(
                        fontWeight: FontWeight.w500,
                        color: AppColors.sage,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            HubSection(
              title: 'Your data',
              children: [
                HubRow(
                  icon: Icons.straighten,
                  title: 'Delete my measurements',
                  subtitle: hub.measurementsAdded == 0
                      ? 'None saved'
                      : '${hub.measurementsAdded} of 8 saved',
                  onTap: hub.measurementsAdded == 0
                      ? null
                      : () => _deleteMeasurements(context, ref),
                ),
                HubRow(
                  icon: Icons.download_outlined,
                  title: 'Download my data',
                  subtitle: 'A copy of your wardrobe and history',
                  onTap: () => context.pushNamed(ExportMyDataScreen.name),
                ),
                HubRow(
                  icon: Icons.delete_forever_outlined,
                  title: 'Delete my account',
                  subtitle:
                      'Permanently remove your profile, wardrobe and history',
                  danger: true,
                  onTap: () => context.pushNamed(DeleteAccountScreen.name),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Center(
              child: TextButton(
                onPressed: () => launchUrl(
                  _privacyUrl,
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Read our Privacy Policy →'),
              ),
            ),
            Text(
              'Zoura follows PIPEDA. All servers are in Canada (AWS ca-central-1).',
              textAlign: TextAlign.center,
              style: HubText.subtitle(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteMeasurements(BuildContext context, WidgetRef ref) async {
    final ok = await AppBottomSheet.show<bool>(
      context,
      builder: (c) => AppBottomSheet(
        title: 'Delete your measurements?',
        actions: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: () => Navigator.of(c).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Delete measurements'),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const Text('Cancel'),
            ),
          ],
        ),
        child: Text(
          'Fit suggestions will fall back to your sizes and style answers. You can add them again any time.',
          textAlign: TextAlign.center,
          style: HubText.subtitle(c).copyWith(fontSize: 13),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(profileHubServiceProvider).deleteMeasurements();
      ref.invalidate(profileHubProvider);
      if (context.mounted) showDrapeToast(context, 'Measurements deleted');
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class _Kept extends StatelessWidget {
  const _Kept({required this.icon, required this.title, required this.detail});

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HubIconTile(icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(title, style: HubText.title(context)),
                  const SizedBox(width: 8),
                  Text(
                    'Stored in Canada 🇨🇦',
                    style: HubText.subtitle(context).copyWith(fontSize: 10),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(detail, style: HubText.subtitle(context)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      for (final h in const [96.0, 28.0, 72.0, 72.0, 72.0, 72.0])
        Container(
          height: h,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.ivoryWarm,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
    ],
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, size: 36, color: AppColors.taupe),
          const SizedBox(height: 12),
          Text(
            "Couldn't load your settings",
            style: HubText.title(context).copyWith(fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Check your connection and try again.',
            textAlign: TextAlign.center,
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
