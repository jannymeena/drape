import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../services/thumbnails.dart';

/// A photo in a screen that shows many of them (grids, carousels, rows):
/// the small thumbnail kept on the phone when there is one — found with a
/// plain file check, so it's drawn on the first frame; otherwise the full
/// photo, after which a thumbnail is made in the background for next time.
/// Screens showing a single photo use the full photo instead.
///
/// Takes the same arguments as [CachedNetworkImage] where they overlap.
class ThumbnailImage extends StatefulWidget {
  const ThumbnailImage({
    super.key,
    required this.imageUrl,
    this.fit,
    this.width,
    this.height,
    this.alignment = Alignment.center,
    this.placeholder,
    this.errorWidget,
    this.cacheManager,
    this.memCacheWidth,
    this.fadeInDuration = const Duration(milliseconds: 150),
    this.thumbMaxAge = const Duration(days: 30),
  });

  final String imageUrl;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final Alignment alignment;
  final PlaceholderWidgetBuilder? placeholder;
  final LoadingErrorWidgetBuilder? errorWidget;

  /// Where the full photo is cached (e.g. the Shop's weekly cache).
  final BaseCacheManager? cacheManager;

  /// Decode width for the full photo while there's no thumbnail yet.
  final int? memCacheWidth;
  final Duration fadeInDuration;

  /// How long a thumbnail is trusted before it's made again (in the
  /// background — the old one shows meanwhile).
  final Duration thumbMaxAge;

  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();
}

class _ThumbnailImageState extends State<ThumbnailImage> {
  @override
  void initState() {
    super.initState();
    _refreshIfNeeded();
  }

  @override
  void didUpdateWidget(ThumbnailImage old) {
    super.didUpdateWidget(old);
    if (old.imageUrl != widget.imageUrl) _refreshIfNeeded();
  }

  /// No thumbnail yet (or an old one): make it in the background. A card
  /// showing the full photo keeps it; the thumbnail is used next time.
  void _refreshIfNeeded() {
    final thumb = Thumbnails.find(widget.imageUrl);
    if (thumb == null || Thumbnails.stale(thumb, widget.thumbMaxAge)) {
      Thumbnails.make(widget.imageUrl, source: widget.cacheManager);
    }
  }

  @override
  Widget build(BuildContext context) {
    final thumb = Thumbnails.find(widget.imageUrl);
    if (thumb == null) return _full(context);
    return Image.file(
      thumb,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      alignment: widget.alignment,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) {
        if (sync || frame != null) return child;
        return widget.placeholder?.call(context, widget.imageUrl) ??
            const SizedBox.expand();
      },
      errorBuilder: (context, error, _) => _full(context),
    );
  }

  Widget _full(BuildContext context) => CachedNetworkImage(
    imageUrl: widget.imageUrl,
    cacheManager: widget.cacheManager,
    fit: widget.fit,
    width: widget.width,
    height: widget.height,
    alignment: widget.alignment,
    memCacheWidth: widget.memCacheWidth,
    fadeInDuration: widget.fadeInDuration,
    placeholder: widget.placeholder,
    errorWidget: widget.errorWidget,
  );
}
