import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/analytics_provider.dart';
import '../../../shared/services/analytics/analytics_events.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/analytics_screen_view.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../../shared/widgets/garment_placeholder.dart';
import '../models/wardrobe_item.dart';
import '../wardrobe_backgrounds.dart';
import '../wardrobe_controller.dart';
import '../wardrobe_service.dart';
import '../widgets/add_to_wardrobe_sheet.dart';
import '../widgets/remove_confirmation_modal.dart';
import '../widgets/wardrobe_picture.dart';
import 'manual_entry_screen.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';

/// Wardrobe item detail (`GET /wardrobe/items/{id}`): the photo (heart for
/// favourite on its bottom right, the edit pencil on its bottom left), the
/// details, and "Log as Worn Today" / "Remove from Wardrobe" at the end of
/// the page. Starter wardrobe pieces aren't the user's clothes: they're
/// marked STARTER, can't be edited, and have nothing about wearing (no cost
/// per wear, worn counts or logging) — only favourite and remove. The
/// "appeared in N outfits" section is omitted — there's no backend endpoint
/// that lists the outfits an item belongs to.
class ItemDetailScreen extends ConsumerWidget {
  static const path = 'items/:id';
  static const name = 'wardrobe_item_detail';

  final String itemId;

  const ItemDetailScreen({super.key, required this.itemId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(wardrobeItemProvider(itemId));

    return AnalyticsScreenView(
      event: AnalyticsEvents.itemDetailViewed,
      child: Scaffold(
        backgroundColor: context.colors.ivory,
        body: SafeArea(
          bottom: false,
          child: item.when(
            loading: () => Column(
              children: [
                _TopBar(onBack: () => context.pop()),
                Expanded(
                  child: Center(
                    child: CircularProgressIndicator(color: context.colors.espresso),
                  ),
                ),
              ],
            ),
            error: (e, _) => Column(
              children: [
                _TopBar(onBack: () => context.pop()),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 40),
                      child: Text(
                        e is ApiException
                            ? e.message
                            : "We couldn't load this item.",
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            data: (item) {
              final mine = !item.isStarterWardrobe;
              return Column(
                children: [
                  _TopBar(onBack: () => context.pop()),
                  Expanded(
                    child: _Body(
                      item: item,
                      onEdit: mine ? () => _edit(context, ref) : null,
                      onToggleFavorite: () => _toggleFavorite(context, ref),
                      onLogWorn: mine ? () => _logWorn(context, ref) : null,
                      onRemove: () => _remove(context, ref, item.name),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    ref.read(analyticsProvider).capture(AnalyticsEvents.itemEditTapped);
    await context.pushNamed(
      ManualEntryScreen.name,
      queryParameters: {'id': itemId},
    );
    // The edit screen invalidates the provider on save; this catches any other
    // return path so the detail reflects the latest item.
    ref.invalidate(wardrobeItemProvider(itemId));
  }

  Future<void> _toggleFavorite(BuildContext context, WidgetRef ref) async {
    try {
      await ref
          .read(wardrobeControllerProvider.notifier)
          .toggleFavorite(itemId);
      ref.invalidate(wardrobeItemProvider(itemId));
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _logWorn(BuildContext context, WidgetRef ref) async {
    try {
      final result = await ref
          .read(wardrobeControllerProvider.notifier)
          .logWorn(itemId);
      ref.read(analyticsProvider).capture(AnalyticsEvents.itemLoggedAsWorn, {
        'already_logged': result.alreadyLoggedToday,
      });
      ref.invalidate(wardrobeItemProvider(itemId));
      if (!context.mounted) return;
      if (result.alreadyLoggedToday) {
        showDrapeToast(
          context,
          'Already logged today',
          icon: Icons.info_outline,
        );
      } else {
        showDrapeToast(context, 'Logged as worn today');
      }
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String name) async {
    final analytics = ref.read(analyticsProvider);
    analytics.capture(AnalyticsEvents.removeItemConfirmationShown);
    final confirmed = await RemoveConfirmationModal.show(
      context,
      itemName: name,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(wardrobeControllerProvider.notifier).deleteItem(itemId);
      analytics.capture(AnalyticsEvents.itemRemoved);
      ref.invalidate(wardrobeCapacityProvider);
      if (!context.mounted) return;
      showDrapeToast(
        context,
        'Removed from wardrobe',
        icon: Icons.remove_circle_outline,
      );
      context.pop();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          // Wardrobe mode can't drop below the minimum: add first.
          action: e.code == 'below_minimum'
              ? SnackBarAction(
                  label: 'Add items',
                  onPressed: () => showAddToWardrobeSheet(context, ref),
                )
              : null,
        ),
      );
    }
  }
}

class _Body extends StatelessWidget {
  final WardrobeItem item;

  /// Null for a starter piece (not the user's to edit).
  final VoidCallback? onEdit;
  final VoidCallback onToggleFavorite;

  /// Null for a starter piece (it isn't worn).
  final VoidCallback? onLogWorn;
  final VoidCallback onRemove;
  const _Body({
    required this.item,
    required this.onEdit,
    required this.onToggleFavorite,
    required this.onLogWorn,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (item.brand != null && item.brand!.isNotEmpty) item.brand,
      'Added ${item.addedLabel}',
    ].join(' · ');

    return ListView(
      padding: EdgeInsets.fromLTRB(
        0,
        4,
        0,
        24 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        _HeroImage(
          item: item,
          onEdit: onEdit,
          onToggleFavorite: onToggleFavorite,
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              if (!item.isStarterWardrobe) ...[
                _CostPerWearCard(item: item),
                const SizedBox(height: 20),
              ],
              _AttributesCard(item: item),
              if (item.description != null && item.description!.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('Notes', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(
                  item.description!,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
              const SizedBox(height: 28),
              _Actions(onLogWorn: onLogWorn, onRemove: onRemove),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  final VoidCallback onBack;
  const _TopBar({required this.onBack});

  @override
  Widget build(BuildContext context) =>
      SubPageAppBar(primary: false, title: 'Item Details', onBack: onBack);
}

class _HeroImage extends StatelessWidget {
  final WardrobeItem item;
  final VoidCallback? onEdit;
  final VoidCallback onToggleFavorite;
  const _HeroImage({
    required this.item,
    required this.onEdit,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final imageUrl = item.displayImageUrl;
    final background = wardrobeBackgroundFor(item.id);
    final placeholder = GarmentPlaceholder(
      category: item.category,
      color: garmentColorFromHex(item.colorHex),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: AspectRatio(
          aspectRatio: 4 / 5,
          child: Stack(
            children: [
              // As on the item's card: a mannequin shot whole on its
              // background, a photo as it is (with a loading indicator while
              // the shot is being made).
              Positioned.fill(
                child: WardrobePicture(
                  imageUrl: imageUrl,
                  placeholder: placeholder,
                  mannequinShot: item.showsMannequinShot,
                  processing: item.awaitingMannequinShot,
                  backgroundAsset: background,
                  shotPadding: const EdgeInsets.all(12),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.espresso,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.categoryLabel.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: context.colors.onAccent,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (item.isStarterWardrobe)
                Positioned(
                  top: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.tanFixed,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'STARTER',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.colors.espressoDark,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              if (onEdit != null)
                Positioned(
                  bottom: 12,
                  left: 12,
                  child: _RoundButton(
                    icon: Icons.edit,
                    tooltip: 'Edit',
                    onTap: onEdit!,
                  ),
                ),
              Positioned(
                bottom: 12,
                right: 12,
                child: _RoundButton(
                  icon: item.isFavorite
                      ? Icons.favorite
                      : Icons.favorite_border,
                  tooltip: item.isFavorite
                      ? 'Remove from favorites'
                      : 'Add to favorites',
                  onTap: onToggleFavorite,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A white circle with an espresso icon, on the photo.
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    child: Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: context.colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: context.colors.espresso, size: 18),
        ),
      ),
    ),
  );
}

class _CostPerWearCard extends StatelessWidget {
  final WardrobeItem item;
  const _CostPerWearCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final cpw = item.costPerWear;
    final hasData = cpw != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.espresso,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'COST PER WEAR',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.colors.brandText.withValues(alpha: 0.7),
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasData ? '\$${cpw.toStringAsFixed(2)}' : '—',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              color: context.colors.brandText,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasData
                ? '${item.wornCount} wears'
                      '${item.purchasePrice != null ? ' · \$${item.purchasePrice!.toStringAsFixed(2)} purchase price' : ''}'
                : 'Add a purchase price and log wears to track cost per wear.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.colors.brandText.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttributesCard extends StatelessWidget {
  final WardrobeItem item;
  const _AttributesCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final rows = <_Attribute>[
      _Attribute('Added', item.addedLabel),
      _Attribute('Category', item.categoryLabel),
      if (item.colorName != null) _Attribute('Color', item.colorName!),
      if (item.pattern != null)
        _Attribute('Pattern', _titleCase(item.pattern!)),
      if (item.material != null) _Attribute('Material', item.material!),
      if (item.formality != null)
        _Attribute('Formality', _titleCase(item.formality!)),
      if (item.season != null && item.season!.isNotEmpty)
        _Attribute('Season', item.season!.map(_titleCase).join(', ')),
      // Wearing is for the user's own clothes, not starter pieces.
      if (!item.isStarterWardrobe) ...[
        _Attribute(
          'Worn',
          item.wornCount == 1 ? 'Once' : '${item.wornCount} times',
        ),
        _Attribute('Last worn', item.lastWornLabel ?? 'Never'),
      ],
    ];

    return Container(
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.taupeSoft),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            _AttributeRow(attribute: rows[i], showDivider: i < rows.length - 1),
        ],
      ),
    );
  }
}

class _Attribute {
  final String label;
  final String value;
  const _Attribute(this.label, this.value);
}

class _AttributeRow extends StatelessWidget {
  final _Attribute attribute;
  final bool showDivider;

  const _AttributeRow({required this.attribute, required this.showDivider});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: showDivider
              ? BorderSide(color: context.colors.taupeSoft.withValues(alpha: 0.6))
              : BorderSide.none,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              attribute.label,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: context.colors.taupe),
            ),
          ),
          Text(
            attribute.value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The page's closing buttons: "Log as Worn Today" (the user's own pieces
/// only) and "Remove from Wardrobe".
class _Actions extends StatelessWidget {
  final VoidCallback? onLogWorn;
  final VoidCallback onRemove;
  const _Actions({required this.onLogWorn, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (onLogWorn != null) ...[
          Material(
            color: context.colors.espresso,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: onLogWorn,
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: Center(
                  child: Text(
                    'Log as Worn Today',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: context.colors.onAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Material(
          color: context.colors.ivory,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: context.colors.error, width: 1.2),
          ),
          child: InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: Center(
                child: Text(
                  'Remove from Wardrobe',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: context.colors.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _titleCase(String s) => s
    .split('_')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');
