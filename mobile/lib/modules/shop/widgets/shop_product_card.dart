import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import '../../today/widgets/today_shop_section.dart';
import '../models/browse.dart';
import '../shop_image_cache.dart';
import '../../../shared/widgets/thumbnail_image.dart';

/// A Shop card (`handoff/Shop_Tab/shop_curated_deals`): the photo with a
/// heart, an optional badge on it (match / reason / sale / "Cached"), the
/// brand in small caps, the name and the price (with the old price struck
/// through on sale).
class ShopProductCard extends StatelessWidget {
  const ShopProductCard({
    super.key,
    required this.product,
    required this.onTap,
    required this.onHeart,
    this.width,
    this.imageAspect = 0.82,
    this.badge,
    this.saleTag = false,
    this.retailerLine = false,
  });

  final BrowseProduct product;
  final VoidCallback onTap;
  final VoidCallback? onHeart;

  /// Fixed width for carousels; null fills the grid cell.
  final double? width;
  final double imageAspect;

  /// Bottom-left pill on the photo ("94% Match", "Staple", "Cached").
  final String? badge;

  /// "-30%" top-left (the Deals row).
  final bool saleTag;

  /// "at COS Online" under the price (the Deals row).
  final bool retailerLine;

  static String price(int cents, String currency) =>
      ShopPick.formatPrice(cents, currency);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = product;
    final card = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: imageAspect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: context.colors.ivoryWarm,
                    child: p.imageUrl.isEmpty
                        ? Icon(
                            Icons.checkroom_outlined,
                            color: context.colors.taupe,
                          )
                        : LayoutBuilder(
                            // Decode at the size it's drawn, not the feed's
                            // full-resolution photo.
                            builder: (context, box) => ThumbnailImage(
                              imageUrl: p.imageUrl,
                              cacheManager: shopImageCache,
                              thumbMaxAge: const Duration(days: 7),
                              fit: BoxFit.cover,
                              memCacheWidth:
                                  box.maxWidth.isFinite && box.maxWidth > 0
                                  ? (box.maxWidth *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .round()
                                  : null,
                              fadeInDuration: const Duration(milliseconds: 150),
                              placeholder: (_, _) => const SizedBox.shrink(),
                              errorWidget: (_, _, _) => Icon(
                                Icons.checkroom_outlined,
                                color: context.colors.taupe,
                              ),
                            ),
                          ),
                  ),
                  if (onHeart != null)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Semantics(
                        button: true,
                        label: p.wishlisted ? 'Remove from saved' : 'Save',
                        child: GestureDetector(
                          onTap: onHeart,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: context.colors.white.withValues(alpha: 0.92),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              p.wishlisted
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              size: 18,
                              color: p.wishlisted
                                  ? context.colors.error
                                  : context.colors.espressoDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (saleTag && p.onSale)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: _Pill(
                        '-${p.discountPercent}%',
                        color: context.colors.error,
                        ink: context.colors.onAccent,
                      ),
                    ),
                  if (badge != null)
                    Positioned(left: 8, bottom: 8, child: _Pill(badge!)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            p.brand.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelSmall?.copyWith(
              color: context.colors.inkSoft,
              letterSpacing: 0.8,
            ),
          ),
          Text(
            p.shortName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(
              color: context.colors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                price(p.priceCents, p.currency),
                style: text.bodyMedium?.copyWith(
                  color: p.onSale ? context.colors.error : context.colors.espressoDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (p.onSale) ...[
                const SizedBox(width: 6),
                Text(
                  price(p.originalPriceCents!, p.currency),
                  style: text.bodySmall?.copyWith(
                    color: context.colors.taupe,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              ],
            ],
          ),
          if (retailerLine && p.retailer.isNotEmpty)
            Text(
              'at ${p.retailer}',
              style: text.bodySmall?.copyWith(color: context.colors.taupe),
            ),
        ],
      ),
    );
    return width == null ? card : SizedBox(width: width, child: card);
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, {this.color, this.ink});

  final String label;
  final Color? color;
  final Color? ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color ?? context.colors.ivory.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: ink ?? context.colors.espressoDark,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
