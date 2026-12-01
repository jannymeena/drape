import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/buy_pill.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';
import '../../../shared/widgets/thumbnail_image.dart';
import '../models/shop.dart';
import '../shop_image_cache.dart';
import '../shop_service.dart';
import '../widgets/wishlist_toast.dart';
import '../widgets/shop_product_card.dart';

class WishlistScreen extends ConsumerWidget {
  static const path = 'wishlist';
  static const name = 'shop_wishlist';

  const WishlistScreen({super.key});

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    WishlistEntry entry,
  ) async {
    try {
      await ref.read(shopServiceProvider).removeFromWishlist(entry.product.id);
      ref.invalidate(wishlistProvider);
      if (context.mounted) showWishlistToast(context, added: false);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items =
        ref.watch(wishlistProvider).valueOrNull ?? const <WishlistEntry>[];
    return Scaffold(
      backgroundColor: context.colors.ivory,
      appBar: const SubPageAppBar(title: 'Wishlist'),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  Text(
                    'SAVED PIECES',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: context.colors.taupe,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Everything you’ve hearted in the Shop. Tap a piece to see '
                    'it at the shop.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  if (items.isEmpty)
                    _EmptyState()
                  else
                    for (final entry in items) ...[
                      _WishCard(
                        entry: entry,
                        // The shop's own page, like a Shop card.
                        onOpen: entry.product.productUrl.isEmpty
                            ? null
                            : () => openProductLink(
                                context,
                                entry.product.productUrl,
                              ),
                        onBuy: entry.product.productUrl.isEmpty
                            ? null
                            : () => openProductLink(
                                context,
                                entry.product.productUrl,
                              ),
                        onRemove: () => _remove(context, ref, entry),
                      ),
                      const SizedBox(height: 16),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WishCard extends StatelessWidget {
  final WishlistEntry entry;
  final VoidCallback? onOpen;
  final VoidCallback? onBuy;
  final VoidCallback onRemove;
  const _WishCard({
    required this.entry,
    this.onOpen,
    this.onBuy,
    required this.onRemove,
  });

  /// "$45 USD" — the product's own currency, as on the Shop cards.
  String _money(int cents) =>
      ShopProductCard.price(cents, entry.product.currency);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: context.colors.ivoryWarm,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          // Text fits beside the photo: name and brand at the top, price and
          // Buy at the bottom, so the card is as tall as the photo (it only
          // grows if the system text size needs more room).
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: _ProductPhoto(url: entry.product.imageUrl),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: _ProductPhoto.size,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.product.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.titleSmall?.copyWith(
                                      color: context.colors.ink,
                                      height: 1.25,
                                    ),
                                  ),
                                  Text(
                                    entry.product.brand,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Semantics(
                              button: true,
                              label: 'Remove from wishlist',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: onRemove,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 4, bottom: 4),
                                  child: Icon(
                                    Icons.delete_outline,
                                    color: context.colors.taupe,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              _money(
                                entry.currentPriceCents ??
                                    entry.addedPriceCents,
                              ),
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (entry.hasDrop)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: context.colors.sageDim.withValues(
                                        alpha: 0.6,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'PRICE DROP ${_money(entry.priceDropCents)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.labelSmall?.copyWith(
                                        color: context.colors.sageContent,
                                        letterSpacing: 0.8,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            if (onBuy != null) ...[
                              const SizedBox(width: 8),
                              BuyPill(onTap: onBuy!),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(Icons.favorite_border, color: context.colors.taupe, size: 44),
          const SizedBox(height: 12),
          Text(
            'Your wishlist is empty',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Tap the heart on any product to save it here.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// The product's photo, from the same week-long cache (and kept thumbnail)
/// as the Shop feed — a saved piece is usually already on the phone. The
/// hanger shows only when the feed has no photo or it fails to load.
class _ProductPhoto extends StatelessWidget {
  const _ProductPhoto({required this.url});

  final String url;

  static const size = 88.0;

  @override
  Widget build(BuildContext context) {
    final hanger = Icon(
      Icons.checkroom_outlined,
      color: context.colors.espresso,
      size: 32,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        color: context.colors.tanFixed,
        alignment: Alignment.center,
        child: url.isEmpty
            ? hanger
            : ThumbnailImage(
                imageUrl: url,
                cacheManager: shopImageCache,
                thumbMaxAge: const Duration(days: 7),
                width: size,
                height: size,
                fit: BoxFit.cover,
                memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                fadeInDuration: const Duration(milliseconds: 150),
                placeholder: (_, _) => const SizedBox.shrink(),
                errorWidget: (_, _, _) => hanger,
              ),
      ),
    );
  }
}
