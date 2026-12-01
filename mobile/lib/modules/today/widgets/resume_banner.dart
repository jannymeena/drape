import 'package:flutter/material.dart';

import '../../../shared/theme/app_colors.dart';
import '../../onboarding/wardrobe_seed/seed_ui.dart';

/// "Complete your ZOURA profile" nudge on Today, set like its neighbour the
/// "Enable wardrobe mode" card (`StarterSeedCard`): title and description
/// across the top, then a Measurements row — icon, label, "added/total"
/// counter, bar. The row is gold until the required measurements are in
/// ([requiredMet]), green from then; the counter counts every measurement
/// ("5/8"). The whole card is tappable (the measurements editor). Once the
/// required ones are in, a close button (top right) offers [onClose].
class ResumeBanner extends StatelessWidget {
  static const _background = Color(0xFFFFF8EC); // warm cream (usage soft)
  static const _gold = Color(0xFFC8901C); // the wardrobe card's gold

  /// Measurements added, of [total].
  final int added;
  final int total;

  /// Every required measurement is in.
  final bool requiredMet;
  final VoidCallback onTap;

  /// Hides the card; offered only once [requiredMet].
  final VoidCallback? onClose;

  const ResumeBanner({
    super.key,
    required this.added,
    required this.total,
    required this.requiredMet,
    required this.onTap,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final tone = requiredMet ? AppColors.sage : _gold;
    final caption = SeedText.caption(context);
    final radius = BorderRadius.circular(12);
    return Material(
      color: _background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: AppColors.goldSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      'Complete your ZOURA profile',
                      style: SeedText.cardTitle(context).copyWith(fontSize: 16),
                    ),
                  ),
                  if (requiredMet && onClose != null)
                    // Tight to the corner: the card's padding is the margin.
                    InkResponse(
                      onTap: onClose,
                      radius: 18,
                      child: Semantics(
                        button: true,
                        label: 'Close',
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.close,
                            size: 18,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                requiredMet
                    ? 'Add the rest for an even closer fit.'
                    : 'Unlock body-aware outfit suggestions',
                style: SeedText.detail(context),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.straighten, size: 14, color: AppColors.ink),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Measurements',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: caption.copyWith(color: AppColors.ink),
                    ),
                  ),
                  Text(
                    '$added/$total',
                    style: caption.copyWith(
                      color: tone,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              SeedBar(value: total == 0 ? 0 : added / total, color: tone),
            ],
          ),
        ),
      ),
    );
  }
}
