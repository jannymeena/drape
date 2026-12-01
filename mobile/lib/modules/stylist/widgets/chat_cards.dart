import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/theme/app_typography.dart';
import '../../../shared/widgets/buy_pill.dart';
import '../../../shared/widgets/shimmer_skeleton.dart';
import '../../today/models/outfit.dart' show WeatherContext;
import '../models/stylist.dart';
import '../../../shared/widgets/thumbnail_image.dart';

/// The stylist's avatar beside an answer.
class StylistMark extends StatelessWidget {
  const StylistMark({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: context.colors.sand,
      shape: BoxShape.circle,
    ),
    child: Icon(
      Icons.auto_awesome,
      size: 18,
      color: context.colors.espressoDark,
    ),
  );
}

class UserBubble extends StatelessWidget {
  const UserBubble({
    super.key,
    required this.text,
    this.photo = false,
    this.status,
  });

  final String text;
  final bool photo;

  /// "Delivered", "Not sent" — under the bubble.
  final String? status;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: context.colors.espresso,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(22),
                topRight: Radius.circular(22),
                bottomLeft: Radius.circular(22),
                bottomRight: Radius.circular(6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (photo)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.photo_outlined,
                          size: 16,
                          color: context.colors.brandText,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Photo attached',
                          style: t.labelMedium?.copyWith(
                            color: context.colors.brandText,
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  text,
                  style: t.bodyLarge?.copyWith(color: context.colors.onAccent),
                ),
              ],
            ),
          ),
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 4),
            child: Text(
              status!,
              style: t.labelSmall?.copyWith(color: context.colors.taupe),
            ),
          ),
      ],
    );
  }
}

/// The stylist's reply text in a white bubble, beside [StylistMark].
class StylistBubble extends StatelessWidget {
  const StylistBubble({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const StylistMark(),
      const SizedBox(width: 10),
      Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: context.colors.white,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22),
              bottomRight: Radius.circular(22),
            ),
            boxShadow: [
              BoxShadow(
                color: context.colors.espressoDark.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: child,
        ),
      ),
    ],
  );
}

/// "14°C clear · curated" under an answer that used the weather.
String weatherCaption(WeatherContext w) =>
    '${w.tempC.round()}°C ${w.condition.toLowerCase()} · curated'.toUpperCase();

Widget _photo(
  BuildContext context,
  String? url, {
  BoxFit fit = BoxFit.cover,
}) => ColoredBox(
  color: context.colors.ivoryWarm,
  child: url == null || url.isEmpty
      ? Center(
          child: Icon(Icons.checkroom_outlined, color: context.colors.taupe),
        )
      : ThumbnailImage(
          imageUrl: url,
          fit: fit,
          errorWidget: (_, _, _) => Center(
            child: Icon(Icons.checkroom_outlined, color: context.colors.taupe),
          ),
        ),
);

/// An outfit from the user's own wardrobe: a 2x2 of their pieces (labelled
/// COAT / KNIT …), the occasion tag, the weather match, the name and note,
/// and "Wear This".
class ChatOutfitCard extends StatelessWidget {
  const ChatOutfitCard({
    super.key,
    required this.outfit,
    required this.onWear,
    this.weather,
    this.width = 300,
  });

  final ChatOutfit outfit;
  final WeatherContext? weather;
  final VoidCallback onWear;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final tiles = outfit.items.take(4).toList();
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: context.colors.espressoDark.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            color: context.colors.ivoryDim,
            padding: const EdgeInsets.all(10),
            child: GridView.count(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.25,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final it in tiles)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _photo(context, it.imageUrl, fit: BoxFit.cover),
                        Positioned(
                          left: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              it.label,
                              style: t.labelSmall?.copyWith(
                                color: context.colors.espressoDark,
                                letterSpacing: 0.8,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (outfit.tag != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.colors.ivoryWarm,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          outfit.tag!.toUpperCase(),
                          style: t.labelSmall?.copyWith(
                            color: context.colors.inkSoft,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    if (weather != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.thermostat,
                            size: 14,
                            color: context.colors.sage,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${weather!.tempC.round()}°C Match',
                            style: t.labelSmall?.copyWith(
                              color: context.colors.sage,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  outfit.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.sectionTitle(context).copyWith(fontSize: 21),
                ),
                if (outfit.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    outfit.note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: outfit.worn
                          ? context.colors.sageDim
                          : context.colors.espressoDark,
                      foregroundColor: outfit.worn
                          ? context.colors.sage
                          : context.colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: outfit.worn ? null : onWear,
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(outfit.worn ? 'Wearing today' : 'Wear This'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A look of shop products to buy (the stylist's "what to buy" answer).
class ChatLookCard extends StatelessWidget {
  const ChatLookCard({super.key, required this.look, this.width = 300});

  final AdvisorLook look;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: context.colors.espressoDark.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: context.colors.tanFixed.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'TO BUY',
                  style: t.labelSmall?.copyWith(
                    color: context.colors.espresso,
                    letterSpacing: 1,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                look.totalLabel,
                style: t.labelLarge?.copyWith(
                  color: context.colors.espressoDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            look.name,
            style: AppTypography.sectionTitle(context).copyWith(fontSize: 21),
          ),
          if (look.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              look.note,
              style: t.bodyMedium?.copyWith(color: context.colors.inkSoft),
            ),
          ],
          const SizedBox(height: 12),
          for (final item in look.items) ...[
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: _photo(context, item.imageUrl),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.shortName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleSmall,
                      ),
                      Text(
                        '${item.brand} · ${item.priceLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: context.colors.taupe),
                      ),
                    ],
                  ),
                ),
                if (item.productUrl.isNotEmpty)
                  BuyPill(
                    onTap: () => openProductLink(context, item.productUrl),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// While the stylist writes: what it's doing, and outfit cards drafting.
class ThinkingCard extends StatefulWidget {
  const ThinkingCard({
    super.key,
    required this.wardrobeCount,
    this.photo = false,
  });

  final int wardrobeCount;
  final bool photo;

  @override
  State<ThinkingCard> createState() => _ThinkingCardState();
}

class _ThinkingCardState extends State<ThinkingCard> {
  int _step = 0;
  late final _ticker = Stream.periodic(
    const Duration(milliseconds: 1800),
    (i) => i,
  ).listen((_) => setState(() => _step++));

  List<String> get _steps => [
    if (widget.photo) 'Looking at your photo…',
    'Reading your wardrobe…',
    'Matching the weather…',
    'Drafting ensembles…',
  ];

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final steps = _steps;
    final pieces = widget.wardrobeCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StylistBubble(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _Dots(),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Text(
                        steps[_step % steps.length],
                        key: ValueKey(_step % steps.length),
                        style: t.titleMedium?.copyWith(color: context.colors.ink),
                      ),
                    ),
                    if (pieces > 0)
                      Text(
                        'Scanning $pieces catalogued piece${pieces == 1 ? '' : 's'}',
                        style: t.bodySmall?.copyWith(color: context.colors.taupe),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(left: 46),
          child: Text(
            'DRAFTING ENSEMBLES',
            style: t.labelMedium?.copyWith(
              color: context.colors.inkSoft,
              letterSpacing: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 260,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.only(left: 46),
            children: const [
              _SkeletonCard(),
              SizedBox(width: 12),
              _SkeletonCard(),
            ],
          ),
        ),
      ],
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) => Container(
    width: 240,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.colors.ivoryDim,
      borderRadius: BorderRadius.circular(24),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ShimmerSkeleton(
          height: 120,
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        SizedBox(height: 12),
        ShimmerSkeleton(width: 150, height: 14),
        SizedBox(height: 8),
        ShimmerSkeleton(width: 100, height: 12),
        Spacer(),
        ShimmerSkeleton(
          height: 40,
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ],
    ),
  );
}

class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Opacity(
              opacity: 0.3 + 0.7 * (((_c.value * 3) - i) % 3 < 1 ? 1 : 0),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: context.colors.espressoDark,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// A send that didn't go through: the question is kept as a draft.
class InterruptedCard extends StatelessWidget {
  const InterruptedCard({
    super.key,
    required this.offline,
    required this.onRetry,
    required this.onBrowseWardrobe,
    this.message,
  });

  final bool offline;
  final String? message;
  final VoidCallback onRetry;
  final VoidCallback onBrowseWardrobe;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const StylistMark(),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: context.colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border(
                top: BorderSide(color: context.colors.tanFixed, width: 3),
              ),
              boxShadow: [
                BoxShadow(
                  color: context.colors.espressoDark.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: context.colors.errorContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        offline ? Icons.wifi_off_rounded : Icons.error_outline,
                        color: context.colors.error,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            offline
                                ? 'Connection interrupted'
                                : "Couldn't answer just now",
                            style: AppTypography.sectionTitle(context).copyWith(
                              fontSize: 20,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            offline
                                ? "I couldn't reach the stylist just now. Your message is saved."
                                : (message ??
                                      'Something went wrong. Your message is saved.'),
                            style: t.bodyMedium?.copyWith(
                              color: context.colors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.colors.ivoryDim,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    "Try again when you're ready — this week's chat allowance "
                    "hasn't been used.",
                    style: t.bodySmall?.copyWith(color: context.colors.inkSoft),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: context.colors.sand,
                      foregroundColor: context.colors.espressoDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Try Again'),
                  ),
                ),
                TextButton(
                  onPressed: onBrowseWardrobe,
                  child: Text(
                    'Browse Wardrobe →',
                    style: t.labelLarge?.copyWith(
                      color: context.colors.espressoDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
