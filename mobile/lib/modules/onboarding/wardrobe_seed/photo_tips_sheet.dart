import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../shared/theme/app_colors.dart';
import 'seed_ui.dart';

enum PhotoTipsChoice { choosePhotos, scan }

/// "For the best results" (Stitch `photo_tips_for_the_best_results`): shown
/// before the camera roll opens. [photosDenied] shows the "Photos are off"
/// banner — the picker reported no library access last time.
Future<PhotoTipsChoice?> showPhotoTipsSheet(
  BuildContext context, {
  bool photosDenied = false,
}) => showSeedSheet<PhotoTipsChoice>(
  context,
  (_) => _PhotoTipsSheet(photosDenied: photosDenied),
);

class _PhotoTipsSheet extends StatelessWidget {
  const _PhotoTipsSheet({required this.photosDenied});

  final bool photosDenied;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SeedGrabber(),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: AppColors.inkSoft),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Text('For the best results', style: SeedText.title(context)),
            const SizedBox(height: 8),
            Text(
              'Clear photos help our auto-tagging detect cuts, colors, and '
              'seasons accurately in seconds.',
              style: SeedText.subtitle(context),
            ),
            const SizedBox(height: 20),
            const Row(
              children: [
                Expanded(
                  child: _Example('tops', 'Camel Knit', Color(0xFFE9D6BC)),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: _Example(
                    'outerwear',
                    'Structured Trench',
                    Color(0xFFEDE3D3),
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: _Example('shoes', 'Chelsea Boots', Color(0xFFE4D5C6)),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const _Tip(
              icon: Icons.checkroom_outlined,
              title: 'One item per photo',
              body:
                  'Capturing a single garment at a time prevents mixed tags '
                  'and incorrect categorization.',
            ),
            const _Tip(
              icon: Icons.crop_free,
              title: 'Lay it flat or hang it, plain background',
              body:
                  'A clean bed, floor, or neutral wall provides the crisp '
                  'contrast our model needs.',
            ),
            const _Tip(
              icon: Icons.wb_sunny_outlined,
              title: 'Good light, no filters',
              body:
                  'Daylight reveals the true undertone and texture. Avoid '
                  'harsh tungsten or flash glare.',
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: seedCard(color: AppColors.ivoryDim),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: AppColors.sage,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Photos of your clothes are stored securely in Canada. '
                      'Please leave people out of the shot.',
                      style: SeedText.detail(context),
                    ),
                  ),
                ],
              ),
            ),
            if (photosDenied) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                decoration: BoxDecoration(
                  color: AppColors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.no_photography_outlined,
                      size: 18,
                      color: AppColors.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Photos are off. Turn them on in Settings.',
                        style: SeedText.detail(
                          context,
                        ).copyWith(color: AppColors.onErrorContainer),
                      ),
                    ),
                    TextButton(
                      // Geolocator's settings deep link opens this app's page
                      // in system Settings on both platforms.
                      onPressed: Geolocator.openAppSettings,
                      child: const Text('Settings'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            SeedPrimaryButton(
              label: 'Choose photos',
              leadingIcon: Icons.photo_library_outlined,
              onPressed: () =>
                  Navigator.of(context).pop(PhotoTipsChoice.choosePhotos),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () =>
                    Navigator.of(context).pop(PhotoTipsChoice.scan),
                icon: const Icon(
                  Icons.center_focus_weak,
                  size: 18,
                  color: AppColors.espressoDark,
                ),
                label: Text(
                  'Scan instead',
                  style: SeedText.option(
                    context,
                  ).copyWith(color: AppColors.espressoDark),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A good-photo example: a garment on a plain warm ground, ticked.
class _Example extends StatelessWidget {
  const _Example(this.category, this.label, this.ground);

  final String category;
  final String label;
  final Color ground;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 0.8,
          child: Container(
            decoration: BoxDecoration(
              color: ground,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              children: [
                Center(
                  child: SeedGarmentIcon(
                    category,
                    size: 44,
                    color: AppColors.espresso,
                  ),
                ),
                const Positioned(
                  top: 6,
                  right: 6,
                  child: Icon(
                    Icons.check_circle,
                    size: 16,
                    color: AppColors.sage,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: SeedText.caption(context).copyWith(color: AppColors.ink),
        ),
      ],
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.ivoryWarm,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: AppColors.espresso),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: SeedText.option(context)),
                const SizedBox(height: 2),
                Text(body, style: SeedText.detail(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
