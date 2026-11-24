import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_colors.dart';
import '../../wardrobe/image_pick.dart';
import '../../wardrobe/models/scan_detection.dart';
import '../../wardrobe/models/wardrobe_item.dart';
import '../../wardrobe/models/wardrobe_mutations.dart';
import '../../wardrobe/wardrobe_service.dart';
import '../widgets/blueprint_chip.dart';
import '../widgets/blueprint_choice_card.dart';
import 'seed_flow.dart';
import 'seed_progress.dart';
import 'seed_scan_screen.dart';
import 'seed_ui.dart';
import 'seed_verify_sheet.dart';

enum _Status { queued, analyzing, saving, added, check, duplicate, issue }

/// One picked photo and where it is in the pipeline.
class _Tile {
  _Tile(this.image, this.number, {this.item, this.detection, _Status? status})
    : status = status ?? _Status.queued;

  final PickedImage image;

  /// 1-based photo number, for "photo #7" in the banner.
  final int number;
  _Status status;
  ScanDetection? detection;

  /// The saved item, once it exists.
  WardrobeItem? item;

  /// The existing piece this one seems to duplicate.
  String? duplicateOf;
  String? error;

  /// The free-plan cap stopped this one; a retry won't help.
  bool capped = false;

  bool get busy =>
      status == _Status.queued ||
      status == _Status.analyzing ||
      status == _Status.saving;
}

/// "Adding Your Clothes" (Stitch `adding_your_clothes_batch_progress_grid`).
///
/// Every photo is scanned **one at a time** (`POST /wardrobe/scan-item`) and
/// saved as soon as its result lands, so the grid and the 15-item ring fill in
/// per photo. A confident scan is saved and ticked; a borderline one
/// (`suggest_manual_entry`) is saved but marked "Check"; a likely duplicate
/// waits for keep-or-remove; a failed read waits for retry or a hand entry.
class SeedBatchScreen extends ConsumerStatefulWidget {
  static const path = 'batch-upload';
  static const name = 'onboarding_wardrobe_batch_upload';

  const SeedBatchScreen({super.key, this.initial = const []});

  /// Photos already picked on the hub.
  final List<PickedImage> initial;

  @override
  ConsumerState<SeedBatchScreen> createState() => _SeedBatchScreenState();
}

class _SeedBatchScreenState extends ConsumerState<SeedBatchScreen> {
  final List<_Tile> _tiles = [];
  final Set<String> _removedIds = {};
  bool _running = false;
  bool _paused = false;
  bool _capReached = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _append(widget.initial);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  void _append(List<PickedImage> images) {
    var n = _tiles.isEmpty
        ? 0
        : _tiles.map((t) => t.number).reduce((a, b) => a > b ? a : b);
    for (final image in images) {
      _tiles.add(_Tile(image, ++n));
    }
  }

  // ─── Derived state ────────────────────────────────────────────────

  /// Everything real in the wardrobe: the server's list plus what this
  /// screen saved (the refetch may not have landed yet), minus removals.
  Map<String, WardrobeItem> _items(List<WardrobeItem>? base) {
    final items = <String, WardrobeItem>{
      for (final i in base ?? const <WardrobeItem>[]) i.id: i,
    };
    for (final t in _tiles) {
      if (t.item != null) items[t.item!.id] = t.item!;
    }
    _removedIds.forEach(items.remove);
    return items;
  }

  SeedProgress _progress() => SeedProgress.of(
    _items(
      ref.read(seedWardrobeProvider).valueOrNull,
    ).values.map((i) => i.category),
  );

  /// The name of a saved piece this detection matches, if any.
  String? _duplicateOf(ScanDetection d) {
    final key = seedDuplicateKey(
      category: d.category,
      color: d.color,
      subcategory: d.subcategory,
    );
    if (key == null) return null;
    for (final i in _items(ref.read(seedWardrobeProvider).valueOrNull).values) {
      final other = seedDuplicateKey(
        category: i.category,
        color: i.colorName,
        subcategory: i.subcategory,
      );
      if (other == key) return i.name;
    }
    return null;
  }

  List<_Tile> _where(_Status s) => _tiles.where((t) => t.status == s).toList();

  // ─── Pipeline ─────────────────────────────────────────────────────

  /// Works through queued photos one by one until none are left, the user
  /// pauses, or the free-plan cap is hit.
  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _paused = false;
    });
    final service = ref.read(wardrobeServiceProvider);
    while (mounted && !_paused && !_capReached) {
      final next = _tiles.where((t) => t.status == _Status.queued).firstOrNull;
      if (next == null) break;
      setState(() => next.status = _Status.analyzing);
      final ScanItemResult result;
      try {
        result = await service.scanItem(next.image);
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          next
            ..status = _Status.issue
            ..error = seedScanErrorMessage(e);
        });
        continue;
      }
      if (!mounted) return;
      final d = result.detection;
      next.detection = d;
      final dup = _duplicateOf(d);
      if (dup != null) {
        setState(() {
          next
            ..status = _Status.duplicate
            ..duplicateOf = dup;
        });
        continue;
      }
      await _save(
        next,
        name: d.suggestedName,
        category: d.category,
        color: d.color,
        needsCheck: result.suggestManualEntry,
      );
    }
    if (mounted) setState(() => _running = false);
  }

  /// Saves a tile's item. 429 = the free plan is full: stop the pipeline.
  Future<void> _save(
    _Tile tile, {
    required String name,
    required String category,
    required String color,
    bool needsCheck = false,
  }) async {
    setState(() => tile.status = _Status.saving);
    final d = tile.detection;
    try {
      final item = await seedCreateItem(
        ref,
        name: name,
        category: category,
        color: color,
        // The garment type only stands while the AI's category does.
        subcategory: d != null && d.category == category ? d.subcategory : null,
        detection: d,
        image: tile.image,
        addedVia: 'batch_upload',
      );
      if (!mounted) return;
      setState(() {
        tile
          ..item = item
          ..status = needsCheck ? _Status.check : _Status.added
          ..error = null;
      });
      SeedFlow.refreshCounts(ref);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        tile.status = _Status.issue;
        if (e.statusCode == 429) {
          _capReached = true;
          tile
            ..capped = true
            ..error = 'Your free plan holds 30 items.';
        } else {
          tile.error = e.message;
        }
      });
    }
  }

  void _retryIssues() {
    setState(() {
      for (final t in _tiles) {
        if (t.status == _Status.issue && !t.capped) t.status = _Status.queued;
      }
    });
    _run();
  }

  Future<void> _addMore() async {
    final choice = await showSeedSheet<String>(
      context,
      (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SeedGrabber(),
            ListTile(
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.espressoDark,
              ),
              title: const Text('Scan with camera'),
              onTap: () => Navigator.of(ctx).pop('camera'),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.espressoDark,
              ),
              title: const Text('Choose photos'),
              onTap: () => Navigator.of(ctx).pop('photos'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'camera') {
      final scanned = await context.pushNamed<List<SeedScanned>>(
        SeedScanScreen.name,
      );
      if (!mounted || scanned == null || scanned.isEmpty) return;
      setState(() {
        var n = _tiles.isEmpty
            ? 0
            : _tiles.map((t) => t.number).reduce((a, b) => a > b ? a : b);
        for (final s in scanned) {
          _tiles.add(
            _Tile(
              s.image,
              ++n,
              item: s.item,
              detection: s.detection,
              status: _Status.added,
            ),
          );
        }
      });
      return;
    }
    await _pickPhotos();
  }

  Future<void> _pickPhotos() async {
    final picked = await seedPickPhotos(context);
    if (!mounted) return;
    if (picked == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Photos are off. Turn them on in Settings.'),
        ),
      );
      return;
    }
    if (picked.isEmpty) return;
    setState(() => _append(picked));
    _run();
  }

  // ─── Tile actions ─────────────────────────────────────────────────

  Future<void> _openTile(_Tile tile) async {
    switch (tile.status) {
      case _Status.added:
      case _Status.check:
        await _verifySaved(tile);
      case _Status.duplicate:
        await _resolveDuplicate(tile);
      case _Status.issue:
        await _resolveIssue(tile);
      case _Status.queued:
      case _Status.analyzing:
      case _Status.saving:
        break;
    }
  }

  Future<void> _verifySaved(_Tile tile) async {
    final item = tile.item!;
    final result = await showSeedVerifySheet(
      context,
      imageBytes: tile.image.bytes,
      name: item.name,
      category: item.category,
      color: item.colorName ?? tile.detection?.color ?? '',
      confidence: tile.detection?.confidence,
    );
    if (!mounted || result == null) return;
    final service = ref.read(wardrobeServiceProvider);
    try {
      switch (result) {
        case SeedVerifyRemoved():
          await service.deleteItem(item.id);
          if (!mounted) return;
          setState(() {
            _removedIds.add(item.id);
            _tiles.remove(tile);
          });
        case SeedVerifyConfirmed(:final name, :final category, :final color):
          final changed =
              name != item.name ||
              category != item.category ||
              color != (item.colorName ?? '');
          var updated = item;
          if (changed) {
            updated = await service.updateItem(
              item.id,
              WardrobeItemInput(
                name: name,
                category: category,
                colorName: color.isEmpty ? null : color,
                colorHex: color.isEmpty ? null : seedKnownHex(color),
              ),
            );
          }
          if (!mounted) return;
          setState(() {
            tile
              ..item = updated
              ..status = _Status.added;
          });
      }
      SeedFlow.refreshCounts(ref);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _resolveDuplicate(_Tile tile) async {
    final d = tile.detection!;
    final result = await showSeedVerifySheet(
      context,
      imageBytes: tile.image.bytes,
      name: d.suggestedName,
      category: d.category,
      color: d.color,
      confidence: d.confidence,
      duplicateOf: tile.duplicateOf,
    );
    if (!mounted || result == null) return;
    switch (result) {
      case SeedVerifyRemoved():
        setState(() => _tiles.remove(tile));
      case SeedVerifyConfirmed(:final name, :final category, :final color):
        await _save(tile, name: name, category: category, color: color);
    }
  }

  Future<void> _keepFirstDuplicate() async {
    final tile = _where(_Status.duplicate).firstOrNull;
    final d = tile?.detection;
    if (tile == null || d == null) return;
    await _save(
      tile,
      name: d.suggestedName,
      category: d.category,
      color: d.color,
    );
  }

  Future<void> _resolveIssue(_Tile tile) async {
    final choice = await showSeedSheet<String>(
      context,
      (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SeedGrabber(),
              Text(
                "Couldn't read photo #${tile.number}",
                style: SeedText.title(context),
              ),
              const SizedBox(height: 4),
              Text(
                tile.error ?? 'Something went wrong.',
                style: SeedText.subtitle(ctx),
              ),
              const SizedBox(height: 8),
              if (!tile.capped)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.refresh,
                    color: AppColors.espressoDark,
                  ),
                  title: const Text('Try again'),
                  onTap: () => Navigator.of(ctx).pop('retry'),
                ),
              if (!tile.capped)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.espressoDark,
                  ),
                  title: const Text('Add it by hand'),
                  onTap: () => Navigator.of(ctx).pop('manual'),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.taupe,
                ),
                title: const Text('Remove photo'),
                onTap: () => Navigator.of(ctx).pop('remove'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'retry':
        setState(() => tile.status = _Status.queued);
        _run();
      case 'manual':
        final item = await context.pushNamed<WardrobeItem>(
          'onboarding_wardrobe_manual_entry',
          extra: tile.image,
        );
        if (!mounted || item == null) return;
        setState(() {
          tile
            ..item = item
            ..status = _Status.added
            ..error = null;
        });
      case 'remove':
        setState(() => _tiles.remove(tile));
    }
  }

  Future<void> _skip() async {
    setState(() => _finishing = true);
    final ok = await SeedFlow.skip(context, ref);
    if (!ok && mounted) setState(() => _finishing = false);
  }

  // ─── Build ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.watch(seedWardrobeProvider);
    final progress = _progress();
    final issues = _where(_Status.issue);
    final duplicates = _where(_Status.duplicate);
    final imported = _tiles.where(
      (t) => t.status == _Status.added || t.status == _Status.check,
    );
    final autoTagged = _tiles.where((t) => t.status == _Status.added).length;
    final ready = _tiles.where((t) => !t.busy).length;

    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        child: Column(
          children: [
            SeedHeader(
              pill: 'Wardrobe seed',
              progress: progress.total / seedGoal,
              trailing: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: TextButton(
                  onPressed: () => context.pop(),
                  child: Text(
                    'Done',
                    style: SeedText.option(
                      context,
                    ).copyWith(fontSize: 13, color: AppColors.espressoDark),
                  ),
                ),
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    sliver: SliverList.list(
                      children: [
                        Text(
                          'Adding your clothes',
                          style: SeedText.title(context),
                        ),
                        const SizedBox(height: 16),
                        _Banner(
                          running: _running,
                          paused: _paused,
                          capReached: _capReached,
                          ready: ready,
                          total: _tiles.length,
                          issues: issues,
                          duplicates: duplicates,
                          onPause: () => setState(() => _paused = true),
                          onResume: _run,
                          onRetry: _retryIssues,
                          onKeepBoth: _keepFirstDuplicate,
                        ),
                        _SummaryCard(
                          progress: progress,
                          running: _running,
                          ready: ready,
                          batchSize: _tiles.length,
                          issues: issues.length,
                          duplicates: duplicates.length,
                          onAdd: _addMore,
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'IMPORTED WARDROBE (${imported.length})',
                                style: seedLabel(context),
                              ),
                            ),
                            if (autoTagged > 0) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: AppColors.sage,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$autoTagged Auto-Categorized',
                                style: SeedText.caption(
                                  context,
                                ).copyWith(color: AppColors.sage),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                      itemCount: _tiles.length + 1,
                      itemBuilder: (_, i) => i == _tiles.length
                          ? _AddMoreTile(onTap: _addMore)
                          : _TileView(
                              tile: _tiles[i],
                              onTap: () => _openTile(_tiles[i]),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            _Footer(
              progress: progress,
              running: _running,
              finishing: _finishing,
              issues: issues,
              duplicates: duplicates,
              onSkip: _skip,
              onReviewIssue: () => _resolveIssue(issues.first),
              onResolveDuplicate: () => _resolveDuplicate(duplicates.first),
              onImport: _pickPhotos,
              onContinue: () async {
                setState(() => _finishing = true);
                await SeedFlow.finish(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The status strip over the summary: reading / couldn't read / duplicate /
/// cap reached / paused. Hidden when there's nothing to say.
class _Banner extends StatelessWidget {
  const _Banner({
    required this.running,
    required this.paused,
    required this.capReached,
    required this.ready,
    required this.total,
    required this.issues,
    required this.duplicates,
    required this.onPause,
    required this.onResume,
    required this.onRetry,
    required this.onKeepBoth,
  });

  final bool running;
  final bool paused;
  final bool capReached;
  final int ready;
  final int total;
  final List<_Tile> issues;
  final List<_Tile> duplicates;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onKeepBoth;

  @override
  Widget build(BuildContext context) {
    final retryable = issues.where((t) => !t.capped).toList();
    final (IconData, String, String, String?, VoidCallback?)? b;
    if (running && !paused) {
      b = (
        Icons.sync,
        'Reading your photo stream',
        'Analyzing cuts and fabric weight ($ready of $total ready)…',
        'Pause',
        onPause,
      );
    } else if (capReached) {
      b = (
        Icons.inventory_2_outlined,
        'Your wardrobe is full',
        'The free plan holds 30 items. Remove one to add another.',
        null,
        null,
      );
    } else if (retryable.isNotEmpty) {
      final n = retryable.length;
      b = (
        Icons.refresh,
        "Couldn't read $n ${n == 1 ? 'item' : 'items'}",
        n == 1
            ? 'Photo #${retryable.first.number}: try again, or tap it to add by hand.'
            : 'Try again, or tap a photo to add it by hand.',
        'Retry',
        onRetry,
      );
    } else if (duplicates.isNotEmpty) {
      final d = duplicates.first;
      b = (
        Icons.filter_none,
        'Duplicate item detected',
        '${d.detection?.suggestedName ?? 'This piece'} seems identical to '
            '${d.duplicateOf == null ? 'an existing piece' : 'your ${d.duplicateOf}'}.',
        'Keep Both',
        onKeepBoth,
      );
    } else if (paused && ready < total) {
      final waiting = total - ready;
      b = (
        Icons.pause_circle_outline,
        'Paused',
        '$waiting ${waiting == 1 ? 'photo' : 'photos'} waiting.',
        'Resume',
        onResume,
      );
    } else {
      b = null;
    }
    if (b == null) return const SizedBox.shrink();
    final (icon, title, desc, action, onAction) = b;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
        decoration: seedCard(color: AppColors.ivoryDim),
        child: Row(
          children: [
            Icon(icon, color: AppColors.espressoDark, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: SeedText.option(context)),
                  const SizedBox(height: 2),
                  Text(desc, style: SeedText.detail(context)),
                ],
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onAction,
                child: Text(
                  action,
                  style: SeedText.option(
                    context,
                  ).copyWith(fontSize: 13, color: AppColors.espressoDark),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.progress,
    required this.running,
    required this.ready,
    required this.batchSize,
    required this.issues,
    required this.duplicates,
    required this.onAdd,
  });

  final SeedProgress progress;
  final bool running;
  final int ready;
  final int batchSize;
  final int issues;
  final int duplicates;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final String headline;
    final String sub;
    if (running) {
      headline = 'Curating your wardrobe…';
      sub = 'Our digital atelier is identifying items and fabrics.';
    } else if (issues > 0) {
      headline =
          'Check $issues ${issues == 1 ? 'photo' : 'photos'} for accuracy';
      sub = 'A quick review will guarantee pristine outfit pairings.';
    } else if (duplicates > 0) {
      headline = 'Potential duplicate found';
      sub = 'Keep your closet tidy by combining identical uploads.';
    } else if (progress.total == 0) {
      headline = progress.headline;
      sub = 'Import 15 photos from your library or shoot quick flat-lays.';
    } else {
      headline = progress.headline;
      sub = progress.complete
          ? 'Your first outfits will come from your own closet.'
          : 'Add 15 pieces to unlock your daily atelier styling edits.';
    }
    final ringValue = running
        ? (batchSize == 0 ? 0.0 : ready / batchSize)
        : progress.total / seedGoal;
    final ringLabel = running
        ? '$ready/$batchSize'
        : '${progress.total}/$seedGoal';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: seedCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SeedRing(
                value: ringValue,
                size: 76,
                stroke: 5,
                child: Text(ringLabel, style: seedSerif(18)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(headline, style: SeedText.cardTitle(context)),
                    const SizedBox(height: 4),
                    Text(sub, style: SeedText.detail(context)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final t in seedTargets) ...[
                  _TargetChip(
                    target: t,
                    count: progress.countOf(t.category),
                    onTap: onAdd,
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TargetChip extends StatelessWidget {
  const _TargetChip({
    required this.target,
    required this.count,
    required this.onTap,
  });

  final SeedTarget target;
  final int count;
  final VoidCallback onTap;

  /// A `BlueprintChip`: picked (espresso) once the target is met.
  @override
  Widget build(BuildContext context) {
    final met = count >= target.target;
    return BlueprintChip(
      label: '${target.label} $count/${target.target}',
      selected: met,
      onTap: onTap,
      leading: Icon(
        met ? Icons.check : Icons.add,
        size: 14,
        color: met ? AppColors.white : AppColors.espresso,
      ),
    );
  }
}

class _TileView extends StatelessWidget {
  const _TileView({required this.tile, required this.onTap});

  final _Tile tile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final category = tile.item?.category ?? tile.detection?.category;
    final busy = tile.busy;

    Widget? badge;
    switch (tile.status) {
      case _Status.added:
        badge = const _RoundBadge(
          icon: Icons.check,
          color: AppColors.sage,
          background: AppColors.white,
        );
      case _Status.check:
        badge = const _PillBadge(
          'Check',
          AppColors.tanFixed,
          AppColors.espressoDark,
        );
      case _Status.duplicate:
        badge = const _PillBadge(
          'Duplicate',
          AppColors.goldSoft,
          AppColors.goldDark,
        );
      case _Status.issue:
        badge = const _RoundBadge(
          icon: Icons.refresh,
          color: AppColors.white,
          background: AppColors.error,
        );
      case _Status.queued:
      case _Status.analyzing:
      case _Status.saving:
        badge = null;
    }

    final String? pill = switch (tile.status) {
      _Status.queued => 'Queued',
      _Status.analyzing => 'Analyzing...',
      _Status.saving => 'Adding...',
      _Status.issue => tile.capped ? 'Not added' : 'Retry',
      _ => category == null ? null : seedCategoryLabel(category),
    };

    return Semantics(
      button: !busy,
      label: 'Photo ${tile.number}, ${pill ?? ''}',
      child: GestureDetector(
        onTap: busy ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.ivoryWarm,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: busy ? 0.25 : 1,
                child: Image.memory(
                  tile.image.bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
              if (busy)
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xCCFFFFFF), Color(0x66E6E2DD)],
                    ),
                  ),
                ),
              if (tile.status == _Status.issue)
                Container(color: AppColors.error.withValues(alpha: 0.18)),
              if (busy)
                Positioned(
                  top: 10,
                  left: 10,
                  child: tile.status == _Status.queued
                      ? const Icon(
                          Icons.schedule,
                          size: 20,
                          color: AppColors.taupe,
                        )
                      : const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.espressoDark,
                          ),
                        ),
                ),
              if (badge != null) Positioned(top: 8, right: 8, child: badge),
              if (pill != null)
                Positioned(
                  left: 8,
                  bottom: 8,
                  right: 8,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        pill,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SeedText.caption(context).copyWith(
                          color: AppColors.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundBadge extends StatelessWidget {
  const _RoundBadge({
    required this.icon,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    width: 26,
    height: 26,
    decoration: BoxDecoration(color: background, shape: BoxShape.circle),
    child: Icon(icon, size: 16, color: color),
  );
}

class _PillBadge extends StatelessWidget {
  const _PillBadge(this.label, this.background, this.color);

  final String label;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(label, style: SeedText.caption(context).copyWith(color: color)),
  );
}

class _AddMoreTile extends StatelessWidget {
  const _AddMoreTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: BlueprintChoiceCard.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: AppColors.ivoryWarm,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.add_a_photo_outlined,
                    color: AppColors.espressoDark,
                    size: 22,
                  ),
                ),
                const SizedBox(height: 8),
                Text('Add more', style: SeedText.option(context)),
                Text(
                  'Camera or Photos',
                  textAlign: TextAlign.center,
                  style: SeedText.detail(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.progress,
    required this.running,
    required this.finishing,
    required this.issues,
    required this.duplicates,
    required this.onSkip,
    required this.onReviewIssue,
    required this.onResolveDuplicate,
    required this.onImport,
    required this.onContinue,
  });

  final SeedProgress progress;
  final bool running;
  final bool finishing;
  final List<_Tile> issues;
  final List<_Tile> duplicates;
  final VoidCallback onSkip;
  final VoidCallback onReviewIssue;
  final VoidCallback onResolveDuplicate;
  final VoidCallback onImport;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final String label;
    final VoidCallback? onPressed;
    IconData? icon;
    final reviewable = issues.where((t) => !t.capped).length;
    if (running) {
      label = 'Analyzing imported pieces...';
      onPressed = null;
    } else if (reviewable > 0) {
      label =
          'Review $reviewable ${reviewable == 1 ? 'item' : 'items'} to proceed';
      onPressed = onReviewIssue;
    } else if (duplicates.isNotEmpty) {
      label = 'Resolve duplicate (${progress.total} of $seedGoal)';
      onPressed = onResolveDuplicate;
    } else if (progress.total == 0) {
      label = 'Import first $seedGoal photos';
      onPressed = onImport;
    } else if (!progress.complete) {
      label = 'Add ${progress.remaining} more to continue';
      icon = Icons.arrow_forward;
      onPressed = null;
    } else {
      label = 'Continue';
      icon = Icons.arrow_forward;
      onPressed = onContinue;
    }
    return SeedBottomBar(
      above: progress.complete
          ? null
          : SeedSkipLink(onPressed: finishing ? null : onSkip),
      button: SeedPrimaryButton(
        label: label,
        icon: icon,
        busy: finishing,
        onPressed: finishing ? null : onPressed,
      ),
    );
  }
}
